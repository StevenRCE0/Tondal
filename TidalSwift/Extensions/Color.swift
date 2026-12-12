//
//  Colors.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 06.10.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI

// MARK: Playback Progress Bar

extension Color {
	static func playbackProgressBarForeground(for colorScheme: ColorScheme) -> Color {
		if colorScheme == .light {
			return .black
		} else {
			return .white
		}
	}
}
