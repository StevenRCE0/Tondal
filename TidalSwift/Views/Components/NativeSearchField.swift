//
//  NativeSearchField.swift
//  TidalSwift
//

#if canImport(AppKit)
import AppKit
import SwiftUI

/// The system search field, with its inset magnifying glass and clear button,
/// and the system's suggestions below it, whose first one is highlighted, so Return chooses it.
///
/// It's drawn flat, as a rounded fill, with the system focus ring around the fill while it has focus.
///
/// Unlike a SwiftUI `TextField`, it only takes focus from a click or `isFocused`,
/// so the window doesn't focus it on its own and Space can control playback.
struct NativeSearchField<Value: Hashable>: NSViewRepresentable {
	let prompt: String
	@Binding var text: String
	@Binding var isFocused: Bool
	/// The suggestions for the text, in sections. None hides them.
	let suggestions: (String) -> [NSSuggestionItemSection<Value>]
	let onSelect: (Value) -> Void
	/// Return, while no suggestions are shown
	let onSubmit: () -> Void
	/// The clear button, after which the text is empty
	var onClear: () -> Void = {}
	/// Where the magnifying glass is centred, in window coordinates, to line it up with other icons
	var iconCenterX: CGFloat? = nil
	
	func makeCoordinator() -> NativeSearchFieldCoordinator {
		NativeSearchFieldCoordinator(callbacks: makeCallbacks())
	}
	
	func makeNSView(context: Context) -> FlatSearchFieldView {
		let view = FlatSearchFieldView()
		let field = view.field
		field.placeholderString = prompt
		field.stringValue = text
		field.delegate = context.coordinator
		field.suggestionsDelegate = context.coordinator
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
		// Only a change from SwiftUI moves focus, not every update,
		// nor one SwiftUI only shows because it hasn't caught up with a reported change yet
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
	
	/// As wide as offered, as tall as the field and its fill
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
	/// The focus last set from SwiftUI or reported to it
	var appliedFocus = false
	/// A focus change reported to SwiftUI that it doesn't show yet
	var pendingFocusReport: Bool?
	/// Choosing a suggestion with Return can also submit the field, so one key press acts once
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
		// Focus can change while SwiftUI updates the view
		Task { @MainActor in
			if self.callbacks.getIsFocused() != isFocused {
				self.callbacks.setIsFocused(isFocused)
			}
			if self.pendingFocusReport == isFocused {
				self.pendingFocusReport = nil
			}
		}
	}
	
	/// Gives up focus once a search is committed, so Space can control playback again.
	/// Clicking the field brings the suggestions back.
	private func endEditing() {
		guard let field = view?.field, field.hasFocus else { return }
		field.window?.makeFirstResponder(nil)
	}
	
	/// Whether the current event wasn't handled yet, marking it handled
	private func takeCurrentEvent() -> Bool {
		guard let timestamp = NSApp.currentEvent?.timestamp else { return true }
		guard timestamp != handledEventTimestamp else { return false }
		handledEventTimestamp = timestamp
		return true
	}
	
	// MARK: Text
	
	func controlTextDidChange(_ notification: Notification) {
		guard let field = notification.object as? NSSearchField else { return }
		callbacks.setText(field.stringValue)
	}
	
	/// After the clear button emptied the field
	func cleared() {
		callbacks.setText("")
		callbacks.onClear()
	}
	
	/// Sent while typing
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
			// Esc gives up focus instead of clearing the field, so Space can control playback again
			control.window?.makeFirstResponder(nil)
			return true
		default:
			return false
		}
	}
	
	// MARK: Suggestions
	
	func textField(_ textField: NSTextField, provideUpdatedSuggestions responseHandler: @escaping (ItemResponse) -> Void) {
		var response = ItemResponse(itemSections: callbacks.suggestions(textField.stringValue))
		response.preferredHighlight = .firstSelectableItem
		response.phase = .final
		responseHandler(response)
	}
	
	/// Highlighting a suggestion leaves the typed text alone
	func textField(_ textField: NSTextField, textCompletionFor item: Item) -> String? {
		nil
	}
	
	func textField(_ textField: NSTextField, didSelect item: Item) {
		if takeCurrentEvent() {
			callbacks.onSelect(item.representedValue)
			// Once the suggestions have finished with the click, so it can't reach what's below them
			DispatchQueue.main.async { [weak self] in
				self?.endEditing()
			}
		}
	}
	
	// MARK: While Focused
	
	/// Clicks elsewhere end editing
	private func startWatchingWhileFocused() {
		if clickMonitor == nil {
			// Most views don't take focus when clicked, which would end editing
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
		// Clicks in the suggestions window come with that window
		guard let view, event.window === view.window else { return }
		let location = view.convert(event.locationInWindow, from: nil)
		if !view.bounds.contains(location) {
			endEditing()
		}
	}
}

/// A search field on a flat rounded fill, instead of the Liquid Glass bezel
final class FlatSearchFieldView: NSView {
	static let cornerRadius: CGFloat = 7
	private static let verticalInset: CGFloat = 5
	
	let field = FocusOnRequestSearchField()
	
	/// Where the magnifying glass is centred, in window coordinates. Nil leaves it where AppKit puts it.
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
		// In the field's coordinates, which the cell draws in
		let buttonCenterX = iconCenterX.flatMap { window != nil ? field.convert(NSPoint(x: $0, y: 0), from: nil).x : nil }
		if let cell = field.cell as? FlatSearchFieldCell, cell.placeButton(centeredAt: buttonCenterX, inBounds: field.bounds) {
			field.needsDisplay = true
			// Editing has its frame already, so it's placed again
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
		// Resolved for the current appearance, as in the old SwiftUI field
		layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
	}
	
	/// Clicks on the fill around the field still focus it
	override func mouseDown(with event: NSEvent) {
		field.requestFocus()
	}
}

/// A search field that refuses focus unless it's clicked or asked to take it,
/// so the window doesn't make it the first responder when it opens or becomes key.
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
	
	/// The focus ring goes around the rounded fill behind the field, which is taller than it,
	/// so it matches what shows as the field
	override var focusRingMaskBounds: NSRect {
		guard let superview else { return bounds }
		return convert(superview.bounds, from: superview)
	}
	
	override func drawFocusRingMask() {
		let radius = FlatSearchFieldView.cornerRadius
		NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: radius, yRadius: radius).fill()
	}
	
	/// While editing, the field editor is the first responder, not the field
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
			// After a click has placed the caret
			DispatchQueue.main.async { [weak self] in
				self?.showSuggestionsForText()
			}
		}
		return didBecome
	}
	
	/// AppKit only asks for suggestions when the text changes, so it's replaced with itself,
	/// which shows them for the text the field has when it gets focus again.
	private func showSuggestionsForText() {
		guard hasFocus, let editor = currentEditor() as? NSTextView, !editor.string.isEmpty else { return }
		let text = editor.string
		let selection = editor.selectedRange()
		// Not a change to undo
		editor.undoManager?.disableUndoRegistration()
		editor.insertText(text, replacementRange: NSRange(location: 0, length: (text as NSString).length))
		editor.undoManager?.enableUndoRegistration()
		editor.setSelectedRange(selection)
	}
	
	override func textDidEndEditing(_ notification: Notification) {
		super.textDidEndEditing(notification)
		// A click on the field ends the editing that taking focus started and begins it again,
		// so only an end that lasts counts as losing focus
		DispatchQueue.main.async { [weak self] in
			guard let self, !self.hasFocus else { return }
			self.allowsFocus = false
			self.focusDidChange?(false)
		}
	}
}

/// Without a bezel, the field editor starts at the field's left edge, over the magnifying glass,
/// so editing gets the same text area as drawing.
final class FlatSearchFieldCell: NSSearchFieldCell {
	/// Where the magnifying glass and the text start, from the field's bounds. Nil leaves them where AppKit puts them.
	///
	/// They're the same for any bounds: when editing starts, AppKit measures the text's inset with other bounds,
	/// where a shift worked out again came out half a point off and moved the placeholder.
	private var placement: (buttonMinX: CGFloat, textMinX: CGFloat)?
	/// While AppKit's own places are asked for, which may ask each other
	private var isMeasuringDefaults = false
	
	/// After the clear button's own action emptied the field
	var onClear: (() -> Void)? {
		didSet { routeClearButton() }
	}
	/// What the clear button did before, which still empties the field, editing included
	private var clearAction: (target: AnyObject?, action: Selector?)
	
	/// AppKit makes the buttons again, as when the control size changes, which drops the action set before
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
	
	/// Centres the magnifying glass at `centerX`, which lines it up with other icons, and moves the text along.
	/// - Returns: Whether that changed anything.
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
	
	/// Keeps its gap to the magnifying glass
	override func searchTextRect(forBounds rect: NSRect) -> NSRect {
		var textRect = super.searchTextRect(forBounds: rect)
		if let placement, !isMeasuringDefaults {
			textRect.size.width = textRect.maxX - placement.textMinX
			textRect.origin.x = placement.textMinX
		}
		return textRect
	}
	
	/// The field editor draws the placeholder a point further than the cell does, so it'd move when the field gets focus.
	/// The cell draws it there too.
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
