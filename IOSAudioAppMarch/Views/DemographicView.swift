//
//  DemographicView.swift
//  IOSAudioAppMarch
//
//  Created by Samuel Bajulaiye on 3/9/26.
//

// Views/DemographicView.swift

import SwiftUI

struct DemographicView: View {

    @State private var name: String = ""
    @State private var age: String = ""
    @State private var gender: String = "Prefer not to say"
    @State private var showError: Bool = false
    @State private var navigate: Bool = false
    @State private var demographic: UserDemographic?

    private let genderOptions = ["Male", "Female", "Non-binary", "Prefer not to say"]

    var body: some View {
        NavigationStack {
            Form {

                // MARK: Details Section
                Section("Your Details") {
                    TextField("Full Name", text: $name)
                        .autocorrectionDisabled()
                        .textContentType(.name)

                    TextField("Age", text: $age)
                        .keyboardType(.numberPad)

                    Picker("Gender", selection: $gender) {
                        ForEach(genderOptions, id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                }

                // MARK: Error Section
                // Only visible when the user taps Continue with invalid input
                if showError {
                    Section {
                        Text("Please enter a valid name and age before continuing")
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }

                // MARK: Continue Section
                Section {
                    Button("Continue") {
                        handleContinue()
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .foregroundStyle(.green)
                }
            }
            .navigationTitle("About You")

            // MARK: Navigation
            // navigationDestination fires when navigate flips to true
            // passes the built UserDemographic forward to RecordingView
            .navigationDestination(isPresented: $navigate) {
                if let demographic {
                    RecordingView(demographic: demographic)
                }
            }
        }
    }

    // MARK: - Validation + Build Demographic

    private func handleContinue() {
        // Trim whitespace before validating
        // so a name of "   " doesn't pass the empty check
        let trimmedName = name.trimmingCharacters(in: .whitespaces)

        guard
            !trimmedName.isEmpty,
            let parsedAge = Int(age),
            parsedAge > 0
        else {
            showError = true
            return
        }

        showError = false

        // Build the model here in the view since DemographicView
        // has no ViewModel — the form state is transient and only
        // needs to exist long enough to pass it to RecordingView
        demographic = UserDemographic(
            id: UUID(),
            name: trimmedName,
            age: parsedAge,
            gender: gender
        )

        navigate = true
    }
}
