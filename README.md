# Collectous for iOS

In-app bug reports and feedback for iPhone and iPad (UIKit and SwiftUI). iOS 13+, Swift Package
Manager, no dependencies.

In Xcode: **File → Add Package Dependencies** → `https://github.com/collectous-org/collectous-ios`

```swift
import Collectous

Collectous.start(apiKey: "pk_live_xxxxxxxxxxxx", invocations: [.shake, .floatingButton])

Collectous.show(.bug)
Collectous.identify(id: user.id, email: user.email, name: user.name)
Collectous.setMetadata(["plan": "pro"])
Collectous.reset()

SecureField("Password", text: $password).collectousMasked()   // SwiftUI
cardLabel.collectousMasked = true                              // UIKit
```

Add the app's Bundle Identifier to the project's allowed domains in the dashboard.

## Build

```sh
xcodebuild -scheme Collectous -destination 'generic/platform=iOS' build
```

To publish: push this folder as the root of the `collectous-org/collectous-ios` GitHub repository and
tag it `1.0.0` — Swift Package Manager resolves versions from git tags.
