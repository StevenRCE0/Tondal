import Foundation
import Observation
import OSLog
import SonosKit

private let logger = Logger(category: "SonosManager")

@Observable
final class SonosManager {
	private static let isEnabledKey = "SonosManager.isEnabled"

	private(set) var groups: [SonosGroupTarget] = []
	private(set) var isDiscovering = false
	private(set) var lastDiscoveryDate: Date?
	private(set) var lastError: String?
	var transportStatus: String = "Idle"

	var isEnabled: Bool {
		didSet {
			UserDefaults.standard.set(isEnabled, forKey: Self.isEnabledKey)
			if isEnabled {
				startDiscovery()
			} else {
				discoveryTask?.cancel()
				isDiscovering = false
				clearSelection()
				groups = []
				lastError = nil
			}
		}
	}

	/// Coordinator UUID of the currently selected Sonos group, or `nil` when outputting to CoreAudio.
	var selectedGroupID: String? {
		didSet {
			if selectedGroupID != oldValue {
				startVolumePolling()
				onSelectionChange?(activeGroup)
			}
		}
	}

	var activeGroup: SonosGroupTarget? {
		guard let selectedGroupID else { return nil }
		return groups.first { $0.id == selectedGroupID }
	}

	@ObservationIgnored var onSelectionChange: ((SonosGroupTarget?) -> Void)?
	@ObservationIgnored private var discoveryTask: Task<Void, Never>?

	/// Volumes from 0 to 1 of the selected group's rooms, by room ID. A room is missing until its volume is known.
	private(set) var roomVolumes: [String: Float] = [:]
	/// The group's volume changed on the speakers, like from the Sonos app
	@ObservationIgnored var onGroupVolumeRefresh: ((Float) -> Void)?
	/// The user set a single room's volume, which changes the group's
	@ObservationIgnored var onRoomVolumeChange: ((Float) -> Void)?
	@ObservationIgnored private let volumeClient = SOAPClient(timeout: 3)
	@ObservationIgnored private var volumePollTask: Task<Void, Never>?
	@ObservationIgnored private var pendingVolumeWrites: [String: VolumeWrite] = [:]
	@ObservationIgnored private var volumeWriteTasks: [String: Task<Void, Never>] = [:]
	@ObservationIgnored private var lastVolumeWrites: [String: ContinuousClock.Instant] = [:]

	private struct VolumeWrite {
		var volume: Float?
		var isMuted: Bool
	}

	init() {
		let enabled = UserDefaults.standard.bool(forKey: Self.isEnabledKey)
		self.isEnabled = enabled
		if enabled {
			startDiscovery()
		}
	}

	func select(group: SonosGroupTarget) {
		selectedGroupID = group.id
	}

	func clearSelection() {
		selectedGroupID = nil
		transportStatus = "Idle"
	}

	func startDiscovery() {
		guard isEnabled, !isDiscovering else { return }
		discoveryTask?.cancel()
		discoveryTask = Task { @MainActor [weak self] in
			await self?.discover()
		}
	}

	@MainActor
	func discover() async {
		guard isEnabled else { return }
		isDiscovering = true
		lastError = nil
		defer {
			isDiscovering = false
			lastDiscoveryDate = Date()
		}

		let client = SOAPClient(timeout: 5)
		let ips = await Discovery.discover(client: client)
		guard !Task.isCancelled else { return }

		guard !ips.isEmpty else {
			groups = []
			if selectedGroupID != nil {
				clearSelection()
			}
			lastError = "No Sonos speakers found on the local network."
			return
		}

		let systems = await Discovery.systems(ips, client: SOAPClient(timeout: 3))
		var discoveredGroups: [SonosGroupTarget] = []

		for system in systems where !system.seed.isEmpty {
			do {
				let household = try await client.loadHousehold(system.seed, withModels: true)
				let roomMap: [String: SonosRoomInfo] = Dictionary(
					uniqueKeysWithValues: household.rooms.values.compactMap { room in
						guard let primaryDevice = household.devices[room.primary], !primaryDevice.ip.isEmpty else {
							return nil
						}
						let info = SonosRoomInfo(
							id: room.primary,
							name: room.name,
							ip: primaryDevice.ip,
							model: primaryDevice.model,
							kind: room.kind,
							software: primaryDevice.software
						)
						return (room.primary, info)
					}
				)

				for group in household.groups {
					guard let coordinator = household.devices[group.coordinator],
						  !coordinator.ip.isEmpty else { continue }
					let groupRooms = group.rooms
						.compactMap { roomMap[$0] }
						.sorted { lhs, rhs in
							if lhs.id == group.coordinator { return true }
							if rhs.id == group.coordinator { return false }
							return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
						}
					guard !groupRooms.isEmpty else { continue }
					discoveredGroups.append(
						SonosGroupTarget(
							id: group.coordinator,
							coordinatorIP: coordinator.ip,
							rooms: groupRooms
						)
					)
				}
			} catch {
				logger.error("Failed loading Sonos household at \(system.seed): \(error.localizedDescription)")
				lastError = error.localizedDescription
			}
		}

		discoveredGroups.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }

		groups = discoveredGroups

		if let selectedGroupID, !discoveredGroups.contains(where: { $0.id == selectedGroupID }) {
			clearSelection()
		}

		if discoveredGroups.isEmpty && lastError == nil {
			lastError = "No playable Sonos groups found."
		} else {
			logger.info("Discovered \(discoveredGroups.count) Sonos group(s)")
		}
	}

	// MARK: - Volume

	/// Like the Sonos app, the group's volume is the average of its rooms'
	var groupVolume: Float? {
		guard let activeGroup else { return nil }
		let volumes = activeGroup.rooms.compactMap { roomVolumes[$0.id] }
		guard !volumes.isEmpty else { return nil }
		return volumes.reduce(0, +) / Float(volumes.count)
	}

	/// Muting leaves the rooms' volumes as they are
	func setGroupVolume(_ volume: Float, isMuted: Bool) {
		guard let activeGroup else { return }
		let current = groupVolume
		for room in activeGroup.rooms {
			var roomVolume: Float?
			if !isMuted {
				if let current, let known = roomVolumes[room.id] {
					roomVolume = Self.roomVolume(known, movingGroupFrom: current, to: volume)
				} else if activeGroup.rooms.count == 1 {
					roomVolume = volume
				}
			}
			if let roomVolume {
				roomVolumes[room.id] = roomVolume
			}
			write(VolumeWrite(volume: roomVolume, isMuted: isMuted), to: room)
		}
	}

	/// Makes the rooms match Tondal's mute, without changing their volumes
	func syncMute(_ isMuted: Bool) {
		for room in activeGroup?.rooms ?? [] {
			write(VolumeWrite(volume: nil, isMuted: isMuted), to: room)
		}
	}

	func setVolume(_ volume: Float, for room: SonosRoomInfo) {
		let volume = min(1, max(0, volume))
		roomVolumes[room.id] = volume
		write(VolumeWrite(volume: volume, isMuted: false), to: room)
		if let groupVolume {
			onRoomVolumeChange?(groupVolume)
		}
	}

	/// Keeps every room between 0 and 1, and their average exactly at the target
	nonisolated static func roomVolume(_ volume: Float, movingGroupFrom current: Float, to target: Float) -> Float {
		let moved: Float
		if target < current {
			moved = volume * target / current
		} else if current < 1 {
			moved = volume + (1 - volume) * (target - current) / (1 - current)
		} else {
			moved = volume
		}
		return min(1, max(0, moved))
	}

	/// Sends one request at a time per room, skipping to the latest value, so a drag neither floods the speaker nor arrives out of order
	private func write(_ write: VolumeWrite, to room: SonosRoomInfo) {
		var write = write
		write.volume = write.volume ?? pendingVolumeWrites[room.id]?.volume
		pendingVolumeWrites[room.id] = write
		lastVolumeWrites[room.id] = .now
		guard volumeWriteTasks[room.id] == nil else { return }
		volumeWriteTasks[room.id] = Task { [weak self, volumeClient] in
			while let next = self?.pendingVolumeWrites.removeValue(forKey: room.id) {
				do {
					if let volume = next.volume {
						try await volumeClient.setVolume(room.ip, Int((volume * 100).rounded()))
					}
					try await volumeClient.setMute(room.ip, next.isMuted)
				} catch {
					logger.error("Failed setting volume of \(room.name): \(error.localizedDescription)")
				}
				self?.lastVolumeWrites[room.id] = .now
			}
			self?.volumeWriteTasks[room.id] = nil
		}
	}

	private func startVolumePolling() {
		volumePollTask?.cancel()
		volumePollTask = nil
		roomVolumes = [:]
		guard selectedGroupID != nil else { return }
		volumePollTask = Task { [weak self] in
			while !Task.isCancelled {
				await self?.refreshVolumes()
				try? await Task.sleep(for: .seconds(2))
			}
		}
	}

	private func refreshVolumes() async {
		guard let group = activeGroup else { return }
		let start = ContinuousClock.now
		let volumes = await withTaskGroup(of: (String, Int?).self) { [volumeClient] tasks in
			for room in group.rooms {
				tasks.addTask { (room.id, try? await volumeClient.volume(room.ip)) }
			}
			var volumes: [String: Int] = [:]
			for await (id, volume) in tasks {
				volumes[id] = volume
			}
			return volumes
		}
		guard !Task.isCancelled, selectedGroupID == group.id else { return }

		for (id, percent) in volumes {
			if let known = roomVolumes[id] {
				// Don't move a slider back while it's being dragged
				if volumeWriteTasks[id] != nil { continue }
				if let lastWrite = lastVolumeWrites[id], lastWrite > start - .milliseconds(750) { continue }
				// Keeps the fraction a group change left, which the speaker rounds away
				if Int((known * 100).rounded()) == percent { continue }
			}
			roomVolumes[id] = Float(percent) / 100
		}
		if let groupVolume {
			onGroupVolumeRefresh?(groupVolume)
		}
	}
}
