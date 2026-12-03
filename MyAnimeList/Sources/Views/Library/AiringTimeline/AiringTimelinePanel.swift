//
//  AiringTimelinePanel.swift
//  AniShelf
//
//  Created by DeepSeek Harness on behalf of Samuel He on 2026/12/2.
//

import DataProvider
import Kingfisher
import SwiftUI
import TMDb

#if !os(macOS)
    import UIKit

    /// Presents the airing timeline as a native full-height sheet.
    ///
    /// The sheet is deliberately a first-class page instead of a floating panel: it gets a
    /// navigation bar, a large title, and the same modal semantics as an entry detail.
    struct LibraryAiringTimelineSheet: View {
        let store: LibraryStore

        var body: some View {
            AiringTimelinePanel(store: store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(.systemGroupedBackground))
        }
    }

    struct AiringTimelinePanel: View {
        @Environment(\.dismiss) private var dismiss
        @Environment(\.verticalSizeClass) private var verticalSizeClass
        @AppStorage(.airingTimelineHistoryDays) private var historyDays = 0

        private let reminders = AiringReminderCoordinator.shared

        @State private var model: AiringTimelineModel
        @State private var selectedItem: AiringTimelineItem?
        @State private var didInitialScroll = false
        @State private var selectedDayID: String?
        @State private var showsHistoryPrompt = false
        @State private var pendingHistoryDayID: String?
        @State private var calendarScrollRequest = 0

        init(store: LibraryStore) {
            _model = State(initialValue: AiringTimelineModel(store: store))
        }

        private var days: [AiringTimelineDay] { model.days }
        private var today: Date { Calendar.autoupdatingCurrent.startOfDay(for: .now) }

        /// Keep the iPad calendar as a compact, centered strip instead of stretching the
        /// seven day cells across the whole page sheet.
        private var usesWideCalendar: Bool {
            UIDevice.current.userInterfaceIdiom == .pad
        }

        /// In phone landscape, the episode card slides in from the trailing half instead
        /// of presenting a bottom sheet that covers the timeline.
        private var isPhoneLandscape: Bool {
            UIDevice.current.userInterfaceIdiom == .phone && verticalSizeClass == .compact
        }

        fileprivate static let clockFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "HH:mm"
            return formatter
        }()

        var body: some View {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if !days.isEmpty {
                            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                                if index == 0, day.isHistory {
                                    historyDivider
                                }
                                daySection(day)
                            }
                        } else {
                            stateContent
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectHidden(true, for: .bottom)
                .safeAreaBar(edge: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("Recently Airing")
                                .font(.system(size: 28, weight: .bold))
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button("Today") {
                                selectToday(proxy)
                            }
                            .buttonStyle(.glass)
                            .tint(.primary)

                            Button("Done") {
                                dismiss()
                            }
                            .buttonStyle(.glass)
                            .tint(.primary)
                        }

                        weekStrip
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.hidden)
                .onAppear {
                    guard !didInitialScroll, let id = initialDayID else { return }
                    didInitialScroll = true
                    selectedDayID = id
                    scrollListToCurrentDay(proxy, id: id)
                }
                .onChange(of: selectedDayID) { _, id in
                    guard let id else { return }
                    withAnimation(.snappy) {
                        proxy.scrollTo(id, anchor: .top)
                    }
                }
                .onChange(of: model.phase) { _, phase in
                    guard phase == .loaded else { return }
                    if let pendingHistoryDayID {
                        self.pendingHistoryDayID = nil
                        didInitialScroll = true
                        selectedDayID = pendingHistoryDayID
                        scrollListToCurrentDay(proxy, id: pendingHistoryDayID)
                        return
                    }
                    guard !didInitialScroll, let id = initialDayID else { return }
                    didInitialScroll = true
                    selectedDayID = id
                    scrollListToCurrentDay(proxy, id: id)
                }
                .task(id: days.count) {
                    guard let id = initialDayID else { return }
                    try? await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled else { return }
                    didInitialScroll = true
                    selectedDayID = id
                    proxy.scrollTo(id, anchor: .top)

                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(id, anchor: .top)
                }
            }
            .background(Color(.systemGroupedBackground))
            .task {
                await reminders.reloadState()
                model.refresh(historyDays: historyDays)
            }
            .onChange(of: historyDays) { _, newValue in
                didInitialScroll = false
                selectedDayID = nil
                model.refresh(historyDays: newValue)
            }
            .onChange(of: model.phase) { _, newPhase in
                guard newPhase == .loaded, !didInitialScroll else { return }
                didInitialScroll = true
                selectedDayID = initialDayID
            }
            .onDisappear {
                model.cancel()
            }
            .sheet(
                item: Binding(
                    get: { isPhoneLandscape ? nil : selectedItem },
                    set: { selectedItem = $0 }
                )
            ) { item in
                AiringTimelineEpisodeDetailSheet(item: item)
            }
            .overlay {
                if isPhoneLandscape, let item = selectedItem {
                    GeometryReader { proxy in
                        ZStack(alignment: .trailing) {
                            Color.black.opacity(0.16)
                                .ignoresSafeArea()
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    withAnimation(.snappy) {
                                        selectedItem = nil
                                    }
                                }

                            AiringTimelineEpisodeDetailSheet(
                                item: item,
                                onDismiss: {
                                    withAnimation(.snappy) {
                                        selectedItem = nil
                                    }
                                }
                            )
                            .frame(width: max(340, proxy.size.width * 0.52))
                            .frame(maxHeight: .infinity)
                            .background(Color(.systemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                            .shadow(color: .black.opacity(0.22), radius: 24, x: -8)
                            .transition(.move(edge: .trailing))
                        }
                        .ignoresSafeArea()
                    }
                    .zIndex(1)
                }
            }
            .animation(.snappy, value: selectedItem?.id)
            .alert("Show History?", isPresented: $showsHistoryPrompt) {
                Button("Show Previous 3 Days") { enableHistory(days: 3) }
                Button("Show Previous 7 Days") { enableHistory(days: 7) }
                Button("Cancel", role: .cancel) { pendingHistoryDayID = nil }
            } message: {
                Text("Show already aired episodes?")
            }
        }

        private func enableHistory(days: Int) {
            let targetDayID = pendingHistoryDayID
            historyDays = days
            showsHistoryPrompt = false

            // The fixture model can finish its refresh without an observable phase change;
            // apply the pending day after the refresh so the selected date is still opened.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard pendingHistoryDayID == targetDayID, let targetDayID else { return }
                pendingHistoryDayID = nil
                didInitialScroll = true
                selectedDayID = targetDayID
            }
        }

        private var initialDayID: String? {
            days.first(where: { !$0.isHistory && $0.date >= today })?.id
                ?? days.first?.id
        }

        private func selectToday(_ proxy: ScrollViewProxy) {
            let id = AiringTimelineItem.dayID(for: today)
            withAnimation(.snappy) {
                selectedDayID = id
                proxy.scrollTo(id, anchor: .top)
            }
            // Also bring the today cell back into the calendar viewport after the user
            // scrolled the week strip.
            calendarScrollRequest += 1
        }

        private var weekStrip: some View {
            Group {
                if usesWideCalendar {
                    weekStripContent
                        .frame(maxWidth: 420)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    weekStripContent
                }
            }
        }

        private var weekStripContent: some View {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(calendarDays, id: \.self) { date in
                            calendarDayCell(for: date)
                        }
                    }
                    .padding(7)
                }
                .scrollIndicators(.hidden)
                .onAppear {
                    scrollCalendarToToday(proxy)
                }
                .onChange(of: historyDays) { _, _ in
                    scrollCalendarToToday(proxy)
                }
                .onChange(of: calendarScrollRequest) { _, _ in
                    scrollCalendarToToday(proxy)
                }
            }
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.regularMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.white.opacity(0.22), lineWidth: 1)
            }
        }

        @ViewBuilder
        private var stateContent: some View {
            switch model.phase {
            case .idle, .loading:
                loadingState
            case .failed(let message):
                errorState(message)
            case .loaded:
                emptyState
            }
        }

        @ViewBuilder
        private var loadingState: some View {
            VStack(spacing: 10) {
                ProgressView()
                Text("Loading airing schedule…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 380)
        }

        @ViewBuilder
        private var emptyState: some View {
            VStack(spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.secondary)
                Text("No upcoming episodes")
                    .font(.headline)
                Text("Add currently airing series to your library to see them here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 28)
                Button("Try Again") {
                    model.refresh(historyDays: historyDays)
                }
                .font(.footnote.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 380)
        }

        @ViewBuilder
        private func errorState(_ message: String) -> some View {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.orange)
                Text("Unable to load the airing schedule")
                    .font(.headline)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 26)
                Button("Try Again") {
                    model.refresh(historyDays: historyDays)
                }
                .font(.footnote.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 380)
        }

        private var historyDivider: some View {
            HStack(spacing: 8) {
                Text("History")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.4)
                    .foregroundStyle(.secondary)
                Rectangle()
                    .fill(.quaternary)
                    .frame(height: 1)
            }
            .padding(.top, 4)
            .padding(.bottom, 2)
            .id("historyTop")
        }

        private func daySection(_ day: AiringTimelineDay) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(dayTitle(day))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(day.isHistory ? .secondary : .primary)
                    Text(dayDateText(day))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(day.items.count == 1 ? "1 episode" : "\(day.items.count) episodes")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
                .padding(.top, 12)
                .padding(.bottom, 5)
                .id(day.id)

                VStack(spacing: 0) {
                    ForEach(day.items) { item in
                        timelineRow(item)
                    }
                }
                .background(alignment: .topLeading) {
                    Rectangle()
                        .fill(.secondary.opacity(0.22))
                        .frame(width: 1)
                        .padding(.leading, 66)
                }
                .popupGlassPanel(cornerRadius: 18)
                .padding(.bottom, 6)
            }
        }

        private func dayTitle(_ day: AiringTimelineDay) -> String {
            let calendar = Calendar.autoupdatingCurrent
            if calendar.isDateInToday(day.date) { return String(localized: "Today") }
            if calendar.isDateInTomorrow(day.date) { return String(localized: "Tomorrow") }
            if isDayAfterTomorrow(day.date) { return String(localized: "Day After Tomorrow") }
            return day.date.formatted(.dateTime.weekday(.wide))
        }

        /// Relative headings (today/tomorrow/day after tomorrow) need the date line to
        /// carry the weekday. A weekday heading already carries it, so the date is only
        /// month/day there.
        private func dayDateText(_ day: AiringTimelineDay) -> String {
            if isDayAfterTomorrow(day.date)
                || Calendar.autoupdatingCurrent.isDateInToday(day.date)
                || Calendar.autoupdatingCurrent.isDateInTomorrow(day.date)
            {
                return day.date.formatted(.dateTime.month().day().weekday(.abbreviated))
            }
            return day.date.formatted(.dateTime.month().day())
        }

        private func isDayAfterTomorrow(_ date: Date) -> Bool {
            let calendar = Calendar.autoupdatingCurrent
            let today = calendar.startOfDay(for: .now)
            guard let dayAfterTomorrow = calendar.date(byAdding: .day, value: 2, to: today) else {
                return false
            }
            return calendar.isDate(date, inSameDayAs: dayAfterTomorrow)
        }

        private func timelineRow(_ item: AiringTimelineItem) -> some View {
            let subscription = reminders.snapshot.subscription(for: item.identity.rawID)

            return Button {
                withAnimation(.snappy) {
                    selectedItem = item
                }
            } label: {
                HStack(spacing: 8) {
                    Text(rowTime(item))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(item.isHistory ? .secondary : timeColor(item))
                        .frame(width: 42, alignment: .trailing)

                    Circle()
                        .fill(item.isHistory ? Color.secondary.opacity(0.45) : timeColor(item))
                        .frame(width: 6, height: 6)
                        .frame(width: 9)
                        .frame(maxHeight: .infinity)

                    TimelinePosterView(image: item.entry.posterImage(.posterThumbnail), width: 38, height: 54, cornerRadius: 7)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(item.displayTitle)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if subscription != nil, !item.isHistory {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.orange)
                                    .padding(4)
                                    .background(.orange.opacity(0.14), in: Circle())
                                    .accessibilityLabel(Text("Reminder On"))
                            }
                        }
                        Text(rowSubtitle(item, subscription: subscription))
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Shows episode details"))
        }

        private func rowTime(_ item: AiringTimelineItem) -> String {
            if item.isHistory { return String(localized: "Aired") }
            if item.isExpected { return String(localized: "TBD") }
            return Self.clockFormatter.string(from: item.airDate)
        }

        private func timeColor(_ item: AiringTimelineItem) -> Color {
            if item.isHistory { return .secondary }
            if item.isExpected { return .secondary }
            return .orange
        }

        private func rowSubtitle(
            _ item: AiringTimelineItem,
            subscription: AiringReminderSubscription?
        ) -> String {
            let episode = item.episodeNumber.map { String(localized: "Episode \($0)") } ?? String(localized: "Episode")
            if item.isHistory { return "\(episode) · \(String(localized: "Aired"))" }
            if item.isExpected { return "\(episode) · \(String(localized: "TMDb expected · time TBD"))" }
            if let subscription {
                let offset = subscription.effectiveTimingOffsetMinutes(
                    defaultTiming: reminders.snapshot.defaultTiming
                )
                return "\(episode) · \(offsetDescription(offset))"
            }
            return episode
        }

        private func offsetDescription(_ minutes: Int) -> String {
            if minutes == 0 { return String(localized: "At airtime") }
            if minutes < 0 { return String(localized: "\(-minutes) min before") }
            return String(localized: "\(minutes) min after")
        }



        private func scrollListToCurrentDay(_ proxy: ScrollViewProxy, id: String) {
            DispatchQueue.main.async {
                proxy.scrollTo(id, anchor: .top)
            }
            // The pinned header's height settles after the first layout pass.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                proxy.scrollTo(id, anchor: .top)
            }
        }

        private var calendarDays: [Date] {
            let calendar = Calendar.autoupdatingCurrent
            let today = calendar.startOfDay(for: .now)
            // Keep the strip filled even when history is off; those dates are shown in a
            // disabled gray state and tapping one offers to enable history.
            let lowerBound = -max(historyDays, 3)
            return (lowerBound...6).compactMap {
                calendar.date(byAdding: .day, value: $0, to: today)
            }
        }

        private func scrollCalendarToToday(_ proxy: ScrollViewProxy) {
            let id = "calendar-\(AiringTimelineItem.dayID(for: today))"
            DispatchQueue.main.async {
                proxy.scrollTo(id, anchor: .center)
            }
        }

        private func calendarDayCell(for date: Date) -> some View {
            let calendar = Calendar.autoupdatingCurrent
            let id = AiringTimelineItem.dayID(for: date)
            let hasItems = days.contains { $0.id == id }
            let selected = selectedDayID == id
            let isToday = calendar.isDateInToday(date)
            let isPastDay = date < today
            let isHistoryDisabled = historyDays == 0 && isPastDay
            // Today keeps its blue accent even inside the selected black pill, so the
            // date and weekday are always identifiable as today.
            let foreground: Color =
                isToday
                ? .blue
                : selected
                    ? Color(.systemBackground)
                    : isHistoryDisabled ? Color(.tertiaryLabel) : .primary
            let secondaryForeground: Color =
                isToday
                ? .blue
                : selected
                    ? Color(.systemBackground)
                    : isHistoryDisabled ? Color(.tertiaryLabel) : .secondary
            let dotColor: Color = hasItems ? (selected ? Color(.systemBackground) : .orange) : .clear
            let background: Color = selected ? .primary : .clear

            return Button {
                if isHistoryDisabled {
                    pendingHistoryDayID = id
                    showsHistoryPrompt = true
                } else {
                    selectedDayID = id
                }
            } label: {
                VStack(spacing: 3) {
                    Text(date.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(secondaryForeground)
                    Text(String(calendar.component(.day, from: date)))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(foreground)
                    Circle()
                        .fill(dotColor)
                        .frame(width: 4, height: 4)
                }
                .frame(width: 44)
                .frame(minHeight: 56)
                .background(background, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(date.formatted(.dateTime.month().day().weekday())))
            .id("calendar-\(id)")
        }
    }

    /// The episode detail as a native medium-height sheet, rather than an inline expanding
    /// card that interrupts the day's rail.
    struct AiringTimelineEpisodeDetailSheet: View {
        @Environment(\.dismiss) private var dismiss
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
        @Environment(LibraryStore.self) private var store
        let item: AiringTimelineItem
        let onDismiss: (() -> Void)?

        private let reminders = AiringReminderCoordinator.shared
        @AppStorage(.episodeProgressTrackingEnabled) private var episodeProgressTrackingEnabled = false
        @State private var reminderError: String?
        @State private var watchedError: String?
        @State private var translation: AiringTimelineTranslationModel
        @State private var testNotificationMessage: String?
        @State private var now = Date.now
        @State private var showsWatchedConfirmation = false
        @State private var showsUnwatchedConfirmation = false
        @State private var markedWatched = false
        @State private var availableWidth: CGFloat = 0

        init(item: AiringTimelineItem, onDismiss: (() -> Void)? = nil) {
            self.item = item
            self.onDismiss = onDismiss
            _translation = State(
                initialValue: AiringTimelineTranslationModel(
                    item: item,
                    targetLanguage: .resolvedAnimeInfoLanguage()
                )
            )
        }

        /// Use the measured sheet width rather than the device idiom so a narrow iPad
        /// window keeps the compact phone layout instead of squeezing the wide card.
        private var usesWideLayout: Bool {
            UIDevice.current.userInterfaceIdiom == .pad && horizontalSizeClass == .regular
        }

        private var widthReader: some View {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { availableWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, width in
                        availableWidth = width
                    }
            }
        }

        var body: some View {
            ScrollView {
                AiringTimelineCard(
                    item: item,
                    subscription: reminders.snapshot.subscription(for: item.identity.rawID),
                    isRefreshing: reminders.isRefreshing,
                    translation: translation,
                    onTranslate: { force in
                        Task { await translation.translate(force: force) }
                    },
                    onToggleReminder: {
                        Task { await toggleReminder() }
                    },
                    canMarkWatched: canMarkWatched,
                    isMarkedWatched: isEpisodeWatched,
                    onMarkWatched: { showsWatchedConfirmation = true },
                    onUnmarkWatched: { showsUnwatchedConfirmation = true },
                    usesWideLayout: usesWideLayout
                )
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 32)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(true, for: .bottom)
            .safeAreaBar(edge: .top, spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 22)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .background(widthReader)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color(.systemGroupedBackground))
            .alert(
                "Reminder",
                isPresented: Binding(
                    get: { reminderError != nil },
                    set: { if !$0 { reminderError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(reminderError ?? "")
            }
            .alert(
                "Test Notification",
                isPresented: Binding(
                    get: { testNotificationMessage != nil },
                    set: { if !$0 { testNotificationMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(testNotificationMessage ?? "")
            }
            .alert("Mark as Watched?", isPresented: $showsWatchedConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("OK") {
                    Task { await markWatched() }
                }
            } message: {
                Text(watchedConfirmationMessage)
            }
            .alert("Remove Watched?", isPresented: $showsUnwatchedConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("OK") {
                    Task { await unmarkWatched() }
                }
            } message: {
                Text(unwatchedConfirmationMessage)
            }
            .alert(
                "Watch Progress",
                isPresented: Binding(
                    get: { watchedError != nil },
                    set: { if !$0 { watchedError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(watchedError ?? "")
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    now = .now
                }
            }
        }

        private var topBarControlWidth: CGFloat {
            usesWideLayout ? 88 : 64
        }

        private var topBarControlHeight: CGFloat {
            usesWideLayout ? 46 : 36
        }

        private var topBar: some View {
            HStack(alignment: .center, spacing: 12) {
                #if DEBUG
                    Button {
                        Task { await scheduleTestNotification() }
                    } label: {
                        Image(systemName: "bell.badge")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: topBarControlWidth, height: topBarControlHeight)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                    .accessibilityLabel(Text("Send Test Notification"))
                #else
                    Color.clear
                        .frame(width: topBarControlWidth, height: topBarControlHeight)
                        .accessibilityHidden(true)
                #endif

                Spacer(minLength: 12)

                Button {
                    if let onDismiss {
                        onDismiss()
                    } else {
                        dismiss()
                    }
                } label: {
                    Text("Done")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: topBarControlWidth, height: topBarControlHeight)
                }
                .buttonStyle(.glass)
                .tint(.primary)
            }
            .overlay {
                Text(item.isHistory ? "Aired Episode" : "Episode Details")
                    .font(.headline)
                    .allowsHitTesting(false)
            }
        }

        /// The timeline model normally holds the same SwiftData object as the library, but
        /// resolving by identity makes progress updates target the object the rest of the app
        /// observes even if a detail session holds a stale reference.
        private var currentEntry: AnimeEntry {
            store.repository.existingEntry(identity: item.identity) ?? item.entry
        }

        private var progressSeasonNumber: Int {
            currentEntry.type.seasonNumber ?? item.seasonNumber ?? 1
        }

        private var watchedThroughEpisode: Int {
            currentEntry.episodeProgress(forSeason: progressSeasonNumber)?.watchedThroughEpisode ?? 0
        }

        private var isEpisodeWatched: Bool {
            guard let episode = item.episodeNumber, canShowWatchedAction else { return false }
            return markedWatched || watchedThroughEpisode >= episode
        }

        private var canShowWatchedAction: Bool {
            guard item.episodeNumber != nil else { return false }
            guard item.airDate <= now else { return false }
            if item.isHistory { return true }
            return Calendar.autoupdatingCurrent.isDateInToday(item.airDate)
        }

        private var canMarkWatched: Bool {
            canShowWatchedAction && !isEpisodeWatched
        }

        private var watchedConfirmationMessage: String {
            let episode = item.episodeNumber ?? 0
            return String.localizedStringWithFormat(
                String(localized: "This will set the watched progress for “%@” to Episode %lld."),
                item.displayTitle,
                Int64(episode)
            )
        }

        private var unwatchedConfirmationMessage: String {
            let episode = item.episodeNumber ?? 0
            if episode <= 1 {
                return String.localizedStringWithFormat(
                    String(localized: "This will remove the watched mark for “%@”."),
                    item.displayTitle
                )
            }
            return String.localizedStringWithFormat(
                String(localized: "This will remove the watched mark for “%@” and move progress back to Episode %lld."),
                item.displayTitle,
                Int64(episode - 1)
            )
        }

        private func markWatched() async {
            guard let episode = item.episodeNumber else { return }
            let season = progressSeasonNumber
            let current = watchedThroughEpisode
            let target = max(current, episode)
            let entry = currentEntry
            if entry.watchStatus != .watching && entry.watchStatus != .watched {
                _ = entry.updateWatchStatus(.watching)
            }
            if target != current {
                _ = entry.updateEpisodeProgress(
                    seasonNumber: season,
                    watchedThroughEpisode: target
                )
            }
            // The main entry detail hides episode progress unless this presentation setting
            // is on. A user marking an episode here explicitly wants that progress shown.
            if !episodeProgressTrackingEnabled {
                episodeProgressTrackingEnabled = true
            }
            do {
                try store.repository.save()
                markedWatched = true
            } catch {
                watchedError = error.localizedDescription
            }
        }

        private func unmarkWatched() async {
            guard let episode = item.episodeNumber else { return }
            let season = progressSeasonNumber
            let target = max(0, episode - 1)
            let entry = currentEntry
            if watchedThroughEpisode != target {
                _ = entry.updateEpisodeProgress(
                    seasonNumber: season,
                    watchedThroughEpisode: target
                )
            }
            if target == 0 {
                if entry.watchStatus == .watching {
                    _ = entry.updateWatchStatus(.planToWatch)
                } else if entry.watchStatus == .watched {
                    _ = entry.updateWatchStatus(.watching)
                }
            } else if entry.watchStatus == .watched {
                // Removing an episode means the series is no longer fully watched.
                _ = entry.updateWatchStatus(.watching)
            }
            do {
                try store.repository.save()
                markedWatched = false
            } catch {
                watchedError = error.localizedDescription
            }
        }

        private func scheduleTestNotification() async {
            #if DEBUG
                let subscription = reminders.snapshot.subscription(for: item.identity.rawID)
                let timingOffset =
                    subscription?.effectiveTimingOffsetMinutes(
                        defaultTiming: reminders.snapshot.defaultTiming
                    )
                    ?? reminders.snapshot.defaultTiming.offsetMinutes
                let showSynopsis = UserDefaults.standard.bool(
                    forKey: .airingReminderShowEpisodeSynopsis
                )
                let scheduled = await AiringEpisodeNotification.scheduleTestNotification(
                    for: item,
                    timingOffsetMinutes: timingOffset,
                    showSynopsis: showSynopsis
                )
                testNotificationMessage =
                    scheduled
                    ? String(localized: "Test notification scheduled. Background the app, then long-press the notification to open the episode details.")
                    : String(localized: "Notifications are disabled. Allow notifications in Settings to test this.")
            #endif
        }

        private func toggleReminder() async {
            guard item.canToggleReminder, let show = item.show else { return }
            if reminders.snapshot.subscription(for: item.identity.rawID) != nil {
                await reminders.disable(entryIdentityRawID: item.identity.rawID)
            } else {
                let result = await reminders.enable(
                    entryIdentity: item.identity,
                    showID: show.id,
                    displayTitle: item.displayTitle,
                    seasonNumber: item.seasonNumber
                )
                if result == .denied {
                    reminderError = String(localized: "Notifications are disabled. Enable them in Settings to receive reminders.")
                }
            }
        }
    }

    private struct TimelinePosterView: View {
        let image: TMDbImage?
        let width: CGFloat
        let height: CGFloat
        let cornerRadius: CGFloat
        @State private var loaded = false

        var body: some View {
            KFImageView(image: image, diskCacheExpiration: .longTerm, imageLoaded: $loaded)
                .scaledToFill()
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .background(.quaternary, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    if !loaded {
                        Image(systemName: "photo")
                            .font(.system(size: 11, weight: .light))
                            .foregroundStyle(.tertiary)
                    }
                }
                .clipped()
        }
    }

    private struct AiringTimelineCard: View {
        let item: AiringTimelineItem
        let subscription: AiringReminderSubscription?
        let isRefreshing: Bool
        let translation: AiringTimelineTranslationModel
        let onTranslate: (Bool) -> Void
        let onToggleReminder: () -> Void
        let canMarkWatched: Bool
        let isMarkedWatched: Bool
        let onMarkWatched: () -> Void
        let onUnmarkWatched: () -> Void
        let usesWideLayout: Bool

        @State private var loaded = false

        private var content: AiringTimelineContent? { item.content }

        private var displayTitle: String {
            if let translatedTitle = translation.resolvedTitle,
                !Self.isGenericMismatch(translatedTitle, episodeNumber: item.episodeNumber)
            {
                return Self.genericEpisodeNumber(in: translatedTitle) == nil
                    ? translatedTitle
                    : episodeLabel
            }
            if let providerTitle = content?.title,
                !providerTitle.isEmpty,
                !Self.isGenericMismatch(providerTitle, episodeNumber: item.episodeNumber)
            {
                return Self.genericEpisodeNumber(in: providerTitle) == nil
                    ? providerTitle
                    : episodeLabel
            }
            // A generic "Episode 10" title on episode 9 is provider noise. Showing the
            // item's localized episode label is safer than displaying a contradictory
            // or untranslated generic title.
            if item.episodeNumber != nil {
                return episodeLabel
            }
            return item.displayTitle
        }

        /// Some providers store a generic episode name that disagrees with the episode
        /// number used for the schedule (for example "Episode 10" on S01E09). Treat that
        /// name as unusable so the card cannot show two different episode numbers.
        private static func isGenericMismatch(_ title: String, episodeNumber: Int?) -> Bool {
            guard let episodeNumber, let genericNumber = genericEpisodeNumber(in: title) else {
                return false
            }
            return genericNumber != episodeNumber
        }

        private static func genericEpisodeNumber(in title: String) -> Int? {
            let patterns = [
                #"^Episode\s+(\d+)$"#,
                #"^第\s*(\d+)\s*[集話话]$"#,
            ]
            for pattern in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                    continue
                }
                let range = NSRange(title.startIndex..<title.endIndex, in: title)
                guard
                    let match = regex.firstMatch(in: title, range: range),
                    let numberRange = Range(match.range(at: 1), in: title)
                else { continue }
                if let number = Int(title[numberRange]) { return number }
            }
            return nil
        }

        private var displayOverview: String? {
            guard let overview = translation.resolvedOverview,
                !overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return overview
        }

        private var showsSeriesLine: Bool {
            displayTitle != item.displayTitle && !item.displayTitle.isEmpty
        }

        private var episodeLabel: String {
            item.episodeNumber.map { String(localized: "Episode \($0)") } ?? String(localized: "Episode")
        }

        var body: some View {
            Group {
                if usesWideLayout {
                    wideLayout
                } else {
                    compactLayout
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .popupGlassPanel(cornerRadius: 20)
            .padding(.bottom, 3)
        }

        private var compactLayout: some View {
            VStack(alignment: .leading, spacing: 0) {
                heroStill

                VStack(alignment: .leading, spacing: 14) {
                    headerContent
                    if let overview = displayOverview { synopsis(overview) }
                    footer
                }
                .padding(16)
            }
        }

        private var wideLayout: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    heroStill
                        .frame(width: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    VStack(alignment: .leading, spacing: 14) {
                        headerContent
                        // Keep reminder/watched controls in the visible header area on a
                        // wide sheet; a long synopsis must not push them below the fold.
                        footer
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let overview = displayOverview { synopsis(overview) }
            }
            .padding(16)
        }

        @ViewBuilder
        private var headerContent: some View {
            kickerRow
            titleBlock
            scheduleLine

            if translation.needsTranslation {
                translationControl
            }
        }

        private func synopsis(_ overview: String) -> some View {
            Text(overview)
                .font(.body)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }

        private var heroStill: some View {
            let image = content?.stillPath.flatMap { TMDbImage(path: $0, variant: .still) }
                ?? item.entry.posterImage(.posterThumbnail)
            return Color.clear
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay {
                    KFImageView(image: image, diskCacheExpiration: .transient, imageLoaded: $loaded)
                        .scaledToFill()
                }
                .background(.quaternary)
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    if !loaded {
                        Image(systemName: "photo")
                            .font(.title2.weight(.light))
                            .foregroundStyle(.tertiary)
                            .padding(16)
                    }
                }
                .accessibilityHidden(true)
        }

        private var kickerRow: some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.isHistory ? "Aired Episode" : "Next Episode")
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(.orange)
                    .tracking(0.3)
                if displayTitle != episodeLabel {
                    Text(episodeLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if !item.isHistory {
                    sourceBadge
                }
            }
        }

        private var titleBlock: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(displayTitle)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if showsSeriesLine {
                    Text(item.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }

        private var scheduleLine: some View {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(scheduleColor)
                Text(scheduleTime)
                    .font(.headline)
                    .foregroundStyle(scheduleColor)
                Text(scheduleDate)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let episodeCode {
                    Text(episodeCode)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }

        @ViewBuilder
        private var footer: some View {
            if canMarkWatched || isMarkedWatched {
                HStack(alignment: .center, spacing: 10) {
                    Spacer(minLength: 0)
                    watchedControl
                }
            } else if item.canToggleReminder || item.isExpected {
                HStack(alignment: .center, spacing: 10) {
                    Spacer(minLength: 0)
                    reminderControl
                }
            }
        }

        @ViewBuilder
        private var watchedControl: some View {
            if isMarkedWatched {
                Button(action: onUnmarkWatched) {
                    Label("Watched", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.green.opacity(0.13), in: Capsule())
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Tap to remove the watched mark"))
            } else {
                Button(action: onMarkWatched) {
                    Label("Mark as Watched", systemImage: "checkmark.circle")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.green.opacity(0.16), in: Capsule())
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
            }
        }

        @ViewBuilder
        private var translationControl: some View {
            VStack(alignment: .leading, spacing: 4) {
                if translation.isTranslating {
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.small)
                        Text("Translating…")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                } else if translation.hasTranslation {
                    HStack(spacing: 8) {
                        Label("AI Translated", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Button("Translate Again") {
                            onTranslate(true)
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                } else {
                    Button("Translate Synopsis", systemImage: "translate") {
                        onTranslate(false)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if let sourceLanguageName = translation.sourceLanguageName {
                    HStack(spacing: 3) {
                        Text("Original")
                        Text(sourceLanguageName)
                    }
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                }

                if let error = translation.errorMessage {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }
        }

        @ViewBuilder
        private var reminderControl: some View {
            if item.canToggleReminder {
                Button(action: onToggleReminder) {
                    Label {
                        Text(subscription == nil ? "Enable Reminder" : "Reminder On")
                    } icon: {
                        Image(systemName: subscription == nil ? "bell" : "bell.fill")
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        subscription == nil ? Color.orange.opacity(0.14) : Color.orange,
                        in: Capsule()
                    )
                    .foregroundStyle(subscription == nil ? .orange : .black)
                }
                .buttonStyle(.plain)
                .disabled(isRefreshing)
            } else if item.isExpected {
                Text("Reminders become available after the time is confirmed")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.trailing)
            }
        }

        private var scheduleTime: String {
            if item.isHistory { return String(localized: "Aired") }
            if item.isExpected { return String(localized: "Time TBD") }
            return AiringTimelinePanel.clockFormatter.string(from: item.airDate)
        }

        private var scheduleDate: String {
            item.airDate.formatted(.dateTime.month().day().weekday(.abbreviated))
        }

        private var scheduleColor: Color {
            item.isHistory || item.isExpected ? .secondary : .orange
        }

        private var episodeCode: String? {
            guard let season = item.seasonNumber, let episode = item.episodeNumber else { return nil }
            return String(format: "S%02dE%02d", season, episode)
        }

        private var sourceBadge: some View {
            Label(sourceLabel, systemImage: "circle.fill")
                .font(.caption2.weight(.semibold))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(sourceColor)
        }

        private var sourceLabel: String {
            switch item.source {
            case .tvMaze: String(localized: "TVmaze confirmed")
            case .tmdbExpected: String(localized: "TMDb expected")
            case .history: String(localized: "Aired")
            case .demo: String(localized: "Demo data")
            }
        }

        private var sourceColor: Color {
            switch item.source {
            case .tvMaze: .green
            case .tmdbExpected: .orange
            case .history, .demo: .secondary
            }
        }
    }
#endif
