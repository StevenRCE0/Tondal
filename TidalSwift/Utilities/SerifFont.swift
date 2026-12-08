//
//  SerifFont.swift
//  TidalSwift
//
//  Created by Antigravity on 08.12.26.
//

import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

extension Font {
	/// Serif heading font using the system serif design for Latin script and explicit
	/// CJK serif fallbacks (`Songti SC`, `Songti TC`, `Hiragino Mincho ProN`, `AppleMyungjo`)
	/// so Chinese, Japanese, and Korean titles do not fall back to sans-serif.
	static func serifHeading(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
		let isBold = weight == .semibold || weight == .bold || weight == .heavy || weight == .black
		let cjkFontNames = [
			isBold ? "STSongti-SC-Bold" : "STSongti-SC-Regular",
			isBold ? "STSongti-TC-Bold" : "STSongti-TC-Regular",
			isBold ? "HiraMinProN-W6" : "HiraMinProN-W3",
			"AppleMyungjo"
		]
		
		#if canImport(AppKit)
		let nsWeight = nsFontWeight(for: weight)
		let baseFont = NSFont.systemFont(ofSize: size, weight: nsWeight)
		let serifDescriptor = baseFont.fontDescriptor.withDesign(.serif) ?? baseFont.fontDescriptor
		let cascadeDescriptors = cjkFontNames.compactMap { name -> NSFontDescriptor? in
			guard NSFont(name: name, size: size) != nil else { return nil }
			return NSFontDescriptor(name: name, size: size)
		}
		let descriptor = cascadeDescriptors.isEmpty
			? serifDescriptor
			: serifDescriptor.addingAttributes([.cascadeList: cascadeDescriptors])
		if let font = NSFont(descriptor: descriptor, size: size) {
			return Font(font)
		}
		return .system(size: size, weight: weight, design: .serif)
		#elseif canImport(UIKit)
		let uiWeight = uiFontWeight(for: weight)
		let baseFont = UIFont.systemFont(ofSize: size, weight: uiWeight)
		let serifDescriptor = baseFont.fontDescriptor.withDesign(.serif) ?? baseFont.fontDescriptor
		let cascadeDescriptors = cjkFontNames.compactMap { name -> UIFontDescriptor? in
			guard UIFont(name: name, size: size) != nil else { return nil }
			return UIFontDescriptor(name: name, size: size)
		}
		let descriptor = cascadeDescriptors.isEmpty
			? serifDescriptor
			: serifDescriptor.addingAttributes([.cascadeList: cascadeDescriptors])
		return Font(UIFont(descriptor: descriptor, size: size))
		#else
		return .system(size: size, weight: weight, design: .serif)
		#endif
	}
	
	#if canImport(AppKit)
	private static func nsFontWeight(for weight: Font.Weight) -> NSFont.Weight {
		switch weight {
		case .ultraLight: return .ultraLight
		case .thin: return .thin
		case .light: return .light
		case .regular: return .regular
		case .medium: return .medium
		case .semibold: return .semibold
		case .bold: return .bold
		case .heavy: return .heavy
		case .black: return .black
		default: return .regular
		}
	}
	#elseif canImport(UIKit)
	private static func uiFontWeight(for weight: Font.Weight) -> UIFont.Weight {
		switch weight {
		case .ultraLight: return .ultraLight
		case .thin: return .thin
		case .light: return .light
		case .regular: return .regular
		case .medium: return .medium
		case .semibold: return .semibold
		case .bold: return .bold
		case .heavy: return .heavy
		case .black: return .black
		default: return .regular
		}
	}
	#endif
}
