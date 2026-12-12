#if canImport(AppKit)
import AppKit
import SwiftUI

struct NativeSearchField<Value: Hashable>: NSViewRepresentable {
	let prompt: String
	@Binding var text: String
	@Binding var isFocused: Bool
	let suggestions: (String) -> [NSSuggestionItemSection<Value>]
	let onSelect: (Value) -> Void
	let onSubmit: () -> Void
	var onClear: () -> Void = {}
	var iconCenterX: CGFloat? = nil
	var offersSuggestions = true
	
	func makeCoordinator() -> NativeSearchFieldCoordinator {
		NativeSearchFieldCoordinator(callbacks: makeCallbacks())
	}
	
	func makeNSView(context: Context) -> FlatSearchFieldView {
		let view = FlatSearchFieldView()
		let field = view.field
		field.placeholderString = prompt
		field.stringValue = text
		field.delegate = context.coordinator
		field.suggestionsDelegate = offersSuggestions ? context.coordinator : nil
		field.target = context.coordinator
		field.action = #selector(NativeSearchFieldCoordinator.searchFieldAction(_:))
		(field.cell as? FlatSearchFieldCell)?.onClear = { [weak coordinator = context.coordinator] in
			coordinator?.cleared()
		}
		field.focusDidChange = { [weak coordinator = context.coordinator] isFocused in
			coordinator?.reportFocus(isFocused)
		}
		context.coordinator.view = view
		field.controlSize = .large

		return view
	}
	
	func updateNSView(_ view: FlatSearchFieldView, context: Context) {
		context.coordinator.callbacks = makeCallbacks()
		view.iconCenterX = iconCenterX
		let field = view.field
		field.placeholderString = prompt
		if field.stringValue != text {
			field.stringValue = text
		}
		if let pending = context.coordinator.pendingFocusReport {
			if isFocused == pending {
				context.coordinator.pendingFocusReport = nil
			}
		} else if isFocused != context.coordinator.appliedFocus {
			context.coordinator.appliedFocus = isFocused
			if isFocused {
				field.requestFocus()
			} else if field.hasFocus {
				field.window?.makeFirstResponder(nil)
			}
		}
	}
	
	func sizeThatFits(_ proposal: ProposedViewSize, nsView view: FlatSearchFieldView, context: Context) -> CGSize? {
		CGSize(width: proposal.width ?? 200, height: view.intrinsicContentSize.height)
	}
	
	static func dismantleNSView(_ view: FlatSearchFieldView, coordinator: NativeSearchFieldCoordinator) {
		coordinator.stopWatchingWhileFocused()
	}
	
	private func makeCallbacks() -> NativeSearchFieldCallbacks {
		NativeSearchFieldCallbacks(
			getText: { text },
			setText: { text = $0 },
			getIsFocused: { isFocused },
			setIsFocused: { isFocused = $0 },
			suggestions: { query in
				suggestions(query).map { section in
					let items = section.items.map { item in
						var erased = NSSuggestionItem<AnyHashable>(
							representedValue: AnyHashable(item.representedValue),
							title: item.title
						)
						erased.attributedTitle = item.attributedTitle
						erased.secondaryTitle = item.secondaryTitle
						erased.attributedSecondaryTitle = item.attributedSecondaryTitle
						erased.image = item.image
						erased.toolTip = item.toolTip
						return erased
					}
					return NSSuggestionItemSection(title: section.title, items: items)
				}
			},
			onSelect: { value in
				if let typed = value.base as? Value {
					onSelect(typed)
				}
			},
			onSubmit: onSubmit,
			onClear: onClear
		)
	}
}

extension NativeSearchField where Value == String {
	init(
		prompt: String,
		text: Binding<String>,
		isFocused: Binding<Bool>,
		iconCenterX: CGFloat? = nil,
		onSubmit: @escaping () -> Void = {}
	) {
		self.init(
			prompt: prompt,
			text: text,
			isFocused: isFocused,
			suggestions: { _ in [] },
			onSelect: { _ in },
			onSubmit: onSubmit,
			iconCenterX: iconCenterX,
			offersSuggestions: false
		)
	}
}

private struct NativeSearchFieldCallbacks {
	var getText: () -> String
	var setText: (String) -> Void
	var getIsFocused: () -> Bool
	var setIsFocused: (Bool) -> Void
	var suggestions: (String) -> [NSSuggestionItemSection<AnyHashable>]
	var onSelect: (AnyHashable) -> Void
	var onSubmit: () -> Void
	var onClear: () -> Void
}

final class NativeSearchFieldCoordinator: NSObject, NSSearchFieldDelegate, NSTextSuggestionsDelegate {
	typealias SuggestionItemType = AnyHashable
	
	fileprivate var callbacks: NativeSearchFieldCallbacks
	weak var view: FlatSearchFieldView?
	var appliedFocus = false
	var pendingFocusReport: Bool?
	private var handledEventTimestamp: TimeInterval?
	private var clickMonitor: Any?
	
	fileprivate init(callbacks: NativeSearchFieldCallbacks) {
		self.callbacks = callbacks
	}
	
	func reportFocus(_ isFocused: Bool) {
		if isFocused {
			startWatchingWhileFocused()
		} else {
			stopWatchingWhileFocused()
		}
		guard appliedFocus != isFocused else { return }
		appliedFocus = isFocused
		pendingFocusReport = isFocused
		Task { @MainActor in
			if self.callbacks.getIsFocused() != isFocused {
				self.callbacks.setIsFocused(isFocused)
			}
			if self.pendingFocusReport == isFocused {
				self.pendingFocusReport = nil
			}
		}
	}
	
	private func endEditing() {
		guard let field = view?.field, field.hasFocus else { return }
		field.window?.makeFirstResponder(nil)
	}
	
	private func takeCurrentEvent() -> Bool {
		guard let timestamp = NSApp.currentEvent?.timestamp else { return true }
		guard timestamp != handledEventTimestamp else { return false }
		handledEventTimestamp = timestamp
		return true
	}

	func controlTextDidChange(_ notification: Notification) {
		guard let field = notification.object as? NSSearchField else { return }
		callbacks.setText(field.stringValue)
	}
	
	func cleared() {
		callbacks.setText("")
		callbacks.onClear()
	}
	
	@objc func searchFieldAction(_ field: NSSearchField) {
		if callbacks.getText() != field.stringValue {
			callbacks.setText(field.stringValue)
		}
	}
	
	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
		switch commandSelector {
		case #selector(NSResponder.insertNewline(_:)):
			if takeCurrentEvent() {
				callbacks.onSubmit()
				endEditing()
			}
			return true
		case #selector(NSResponder.cancelOperation(_:)):
			control.window?.makeFirstResponder(nil)
			return true
		default:
			return false
		}
	}

	func textField(_ textField: NSTextField, provideUpdatedSuggestions responseHandler: @escaping (ItemResponse) -> Void) {
		var response = ItemResponse(itemSections: callbacks.suggestions(textField.stringValue))
		response.preferredHighlight = .firstSelectableItem
		response.phase = .final
		responseHandler(response)
	}
	
	func textField(_ textField: NSTextField, textCompletionFor item: Item) -> String? {
		nil
	}
	
	func textField(_ textField: NSTextField, didSelect item: Item) {
		if takeCurrentEvent() {
			callbacks.onSelect(item.representedValue)
			DispatchQueue.main.async { [weak self] in
				self?.endEditing()
			}
		}
	}

	private func startWatchingWhileFocused() {
		if clickMonitor == nil {
			clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
				MainActor.assumeIsolated {
					self?.endEditingIfOutside(event)
				}
				return event
			}
		}
	}
	
	func stopWatchingWhileFocused() {
		if let clickMonitor {
			NSEvent.removeMonitor(clickMonitor)
			self.clickMonitor = nil
		}
	}
	
	private func endEditingIfOutside(_ event: NSEvent) {
		guard let view, event.window === view.window else { return }
		let location = view.convert(event.locationInWindow, from: nil)
		if !view.bounds.contains(location) {
			endEditing()
		}
	}
}

final class FlatSearchFieldView: NSView {
	static let cornerRadius: CGFloat = 7
	private static let verticalInset: CGFloat = 5
	
	let field = FocusOnRequestSearchField()
	
	var iconCenterX: CGFloat? {
		didSet {
			if iconCenterX != oldValue {
				needsLayout = true
			}
		}
	}
	
	override init(frame frameRect: NSRect) {
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.cornerRadius = Self.cornerRadius
		layer?.cornerCurve = .continuous
		
		field.isBezeled = false
		field.isBordered = false
		field.drawsBackground = false
		field.translatesAutoresizingMaskIntoConstraints = false
		addSubview(field)
		NSLayoutConstraint.activate([
			field.leadingAnchor.constraint(equalTo: leadingAnchor),
			field.trailingAnchor.constraint(equalTo: trailingAnchor),
			field.centerYAnchor.constraint(equalTo: centerYAnchor),
		])
		setContentHuggingPriority(.defaultLow, for: .horizontal)
	}
	
	override func layout() {
		super.layout()
		let buttonCenterX = iconCenterX.flatMap { window != nil ? field.convert(NSPoint(x: $0, y: 0), from: nil).x : nil }
		if let cell = field.cell as? FlatSearchFieldCell, cell.placeButton(centeredAt: buttonCenterX, inBounds: field.bounds) {
			field.needsDisplay = true
			if let editor = field.currentEditor() {
				editor.frame = cell.searchTextRect(forBounds: field.bounds)
			}
		}
	}
	
	@available(*, unavailable)
	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	override var intrinsicContentSize: NSSize {
		NSSize(width: NSView.noIntrinsicMetric, height: field.intrinsicContentSize.height + 2 * Self.verticalInset)
	}
	
	override var wantsUpdateLayer: Bool { true }
	
	override func updateLayer() {
		layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
	}
	
	override func mouseDown(with event: NSEvent) {
		field.requestFocus()
	}
}

final class FocusOnRequestSearchField: NSSearchField {
	var focusDidChange: ((Bool) -> Void)?
	private var allowsFocus = false
	
	override class var cellClass: AnyClass? {
		get { FlatSearchFieldCell.self }
		set { super.cellClass = newValue }
	}
	
	override var acceptsFirstResponder: Bool {
		allowsFocus && super.acceptsFirstResponder
	}
	
	override var focusRingMaskBounds: NSRect {
		guard let superview else { return bounds }
		return convert(superview.bounds, from: superview)
	}
	
	override func drawFocusRingMask() {
		let radius = FlatSearchFieldView.cornerRadius
		NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: radius, yRadius: radius).fill()
	}
	
	var hasFocus: Bool {
		guard let editor = window?.firstResponder as? NSText else { return false }
		return editor.delegate === self
	}
	
	func requestFocus() {
		allowsFocus = true
		if !hasFocus {
			window?.makeFirstResponder(self)
		}
	}
	
	override func mouseDown(with event: NSEvent) {
		allowsFocus = true
		super.mouseDown(with: event)
	}
	
	override func becomeFirstResponder() -> Bool {
		let didBecome = super.becomeFirstResponder()
		if didBecome {
			focusDidChange?(true)
			DispatchQueue.main.async { [weak self] in
				self?.showSuggestionsForText()
			}
		}
		return didBecome
	}
	
	private func showSuggestionsForText() {
		guard hasFocus, let editor = currentEditor() as? NSTextView, !editor.string.isEmpty else { return }
		let text = editor.string
		let selection = editor.selectedRange()
		editor.undoManager?.disableUndoRegistration()
		editor.insertText(text, replacementRange: NSRange(location: 0, length: (text as NSString).length))
		editor.undoManager?.enableUndoRegistration()
		editor.setSelectedRange(selection)
	}
	
	override func textDidEndEditing(_ notification: Notification) {
		super.textDidEndEditing(notification)
		DispatchQueue.main.async { [weak self] in
			guard let self, !self.hasFocus else { return }
			self.allowsFocus = false
			self.focusDidChange?(false)
		}
	}
}

final class FlatSearchFieldCell: NSSearchFieldCell {
	private var placement: (buttonMinX: CGFloat, textMinX: CGFloat)?
	private var isMeasuringDefaults = false
	
	var onClear: (() -> Void)? {
		didSet { routeClearButton() }
	}
	private var clearAction: (target: AnyObject?, action: Selector?)
	
	override func resetCancelButtonCell() {
		super.resetCancelButtonCell()
		routeClearButton()
	}
	
	private func routeClearButton() {
		guard let button = cancelButtonCell, button.action != #selector(clearButtonClicked(_:)) else { return }
		clearAction = (button.target, button.action)
		button.target = self
		button.action = #selector(clearButtonClicked(_:))
	}
	
	@objc private func clearButtonClicked(_ sender: Any?) {
		if let action = clearAction.action {
			NSApp.sendAction(action, to: clearAction.target, from: sender)
		}
		onClear?()
	}
	
	func placeButton(centeredAt centerX: CGFloat?, inBounds bounds: NSRect) -> Bool {
		var newPlacement: (buttonMinX: CGFloat, textMinX: CGFloat)?
		if let centerX {
			isMeasuringDefaults = true
			let buttonRect = super.searchButtonRect(forBounds: bounds)
			let textRect = super.searchTextRect(forBounds: bounds)
			isMeasuringDefaults = false
			let shift = centerX - buttonRect.midX
			newPlacement = (buttonRect.minX + shift, textRect.minX + shift)
		}
		guard newPlacement?.buttonMinX != placement?.buttonMinX || newPlacement?.textMinX != placement?.textMinX else {
			return false
		}
		placement = newPlacement
		return true
	}
	
	override func searchButtonRect(forBounds rect: NSRect) -> NSRect {
		var buttonRect = super.searchButtonRect(forBounds: rect)
		if let placement, !isMeasuringDefaults {
			buttonRect.origin.x = placement.buttonMinX
		}
		return buttonRect
	}
	
	override func searchTextRect(forBounds rect: NSRect) -> NSRect {
		var textRect = super.searchTextRect(forBounds: rect)
		if let placement, !isMeasuringDefaults {
			textRect.size.width = textRect.maxX - placement.textMinX
			textRect.origin.x = placement.textMinX
		}
		return textRect
	}
	
	private static let editingPlaceholderOffset: CGFloat = 1
	
	override func drawingRect(forBounds rect: NSRect) -> NSRect {
		var drawingRect = super.drawingRect(forBounds: rect)
		if stringValue.isEmpty, (controlView as? NSTextField)?.currentEditor() == nil {
			drawingRect.origin.x += Self.editingPlaceholderOffset
			drawingRect.size.width -= Self.editingPlaceholderOffset
		}
		return drawingRect
	}
	
	override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
		super.edit(withFrame: searchTextRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
	}
	
	override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
		super.select(withFrame: searchTextRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
	}
}
#endif
