import SwiftUI

/// Which calendars show, by account.
struct CalendarChooser: View {
    let calendar: CalendarStore

    var body: some View {
        @Bindable var calendar = calendar

        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                // They come sorted by account.
                ForEach(Array(calendar.calendars.enumerated()), id: \.element.id) { index, info in
                    if index == 0 || calendar.calendars[index - 1].account != info.account {
                        Text(info.account)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, index == 0 ? 0 : 6)
                    }
                    row(info.name, info, isOn: Binding(get: { !calendar.isHidden(info) }, set: { calendar.hide(!$0, info) }))
                }
                if !calendar.calendars.isEmpty { Divider().padding(.vertical, 4) }
                row(CalendarEvent.onlyInTug, nil, isOn: Binding(get: { !calendar.hidesOwn }, set: { calendar.hidesOwn = !$0 }))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 240)
        .frame(maxHeight: 420)
        // As high as its rows, up to that.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ name: String, _ info: MacCalendarInfo?, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 6) {
                EventMark(calendar: info, size: 9)
                Text(name).lineLimit(1)
            }
        }
        .toggleStyle(.checkbox)
        .help(name)
    }
}
