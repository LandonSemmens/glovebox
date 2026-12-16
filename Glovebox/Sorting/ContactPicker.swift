import SwiftUI
import ContactsUI

/// Apple's contact picker. It runs in its own process and hands back only the contact the
/// person taps, so Glovebox needs no Contacts permission and never sees the address book.
struct ContactPicker: UIViewControllerRepresentable {
    /// Called with the display name of the chosen contact, or nil when cancelled.
    let onFinish: (String?) -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let vc = CNContactPickerViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onFinish: (String?) -> Void
        init(onFinish: @escaping (String?) -> Void) { self.onFinish = onFinish }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { onFinish(nil) }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            onFinish(ContactName.display(contact))
        }
    }
}

enum ContactName {
    /// A company contact uses the company name; a person uses first and last name.
    static func display(_ c: CNContact) -> String? {
        let person = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        let candidates = c.contactType == .organization
            ? [c.organizationName, person, c.nickname]
            : [person, c.organizationName, c.nickname]
        return candidates.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

/// A button that opens the picker in a sheet.
struct PickContactButton: View {
    let title: String
    let onPick: (String) -> Void
    @State private var show = false

    var body: some View {
        Button { show = true } label: { Label(title, systemImage: "person.crop.circle.badge.plus") }
            .sheet(isPresented: $show) {
                ContactPicker { name in
                    show = false
                    if let name { onPick(name) }
                }
                .ignoresSafeArea()
            }
    }
}
