# 054.018 — Mac Debug widget registration

[Swift Build registers Mac apps at build time](https://github.com/swiftlang/swift-build/blob/main/Sources/SWBTaskConstruction/TaskProducers/OtherTaskProducers/ProductPostprocessingTaskProducer.swift), even without a launch. PlugInKit selected the Debug extension while WidgetKit ran the installed copy. WidgetKit generated 24 entries, but Notification Center rejected the archive with `Widget extension could not be looked up`. Removing the Debug registration and refreshing the installed app’s registration restored live content within two seconds.

Only the Mac Debug extension gets the `.debug` bundle ID suffix. Keep the app identity and App Group shared for development signing, library access and sync. This separates extension registration, not data. Mac Release and iOS keep their existing IDs so installed widgets keep their configurations.
