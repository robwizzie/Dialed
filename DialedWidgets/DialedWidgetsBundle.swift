//
//  DialedWidgetsBundle.swift
//  DialedWidgets
//
//  Entry point for the widget extension.
//

import SwiftUI
import WidgetKit

@main
struct DialedWidgetsBundle: WidgetBundle {
    var body: some Widget {
        DialedMyDayWidget()
        DialedTodayWidget()
        DialedWaterWidget()
        DialedFuelWidget()
        DialedScoreWidget()
        DialedBodyWidget()
        DialedChallengeWidget()
        WorkoutLiveActivity()
    }
}
