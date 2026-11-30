# Install KeymapShift

KeymapShift requires macOS 15 or newer. Release DMGs contain a universal app for Apple silicon and Intel Macs; Xcode and Python are not needed to run it.

Use the signed, notarized `.dmg` from [GitHub Releases](https://github.com/ywdagency/keymapshift/releases). Open the disk image and drag **KeymapShift.app** onto **Applications**. Eject the image, then open KeymapShift from Applications. The app runs in the menu bar. Public release availability is recorded in the repository README; files marked `preview` are ad-hoc signed packaging checks rather than installation releases.

In KeymapShift, missing access opens a visual setup window. Click **Open System Settings**, then enable KeymapShift in **Accessibility** (called **Device Control and Data Access** on macOS 27). Only this permission is needed; Accessibility covers keyboard listening and posting as well as safe text correction. If KeymapShift is absent, choose **Can’t find KeymapShift?** to drag the app into the list or reveal it in Finder and add it with `+`. Access is checked every three seconds, on application activation, and after wake without prompting. Setup confirms completion only after keyboard monitoring starts. A restart may be required if macOS requests one. Older public builds request Input Monitoring and Accessibility separately.

Enable the English, Russian, and/or Ukrainian input sources you intend to use in macOS Keyboard settings, then select the corresponding layouts in KeymapShift. Test with disposable text first: this is experimental software with an incomplete cross-app compatibility matrix. `Control+Option+Space` pauses or resumes correction. Immediate Esc restores the most recent eligible correction and saves a permanent exception for its original spelling and layout.

When upgrading from TypeSwitch, quit it first. Copy KeymapShift.app into the same Applications folder, then open it and check your settings and learned words. Move the old TypeSwitch.app to the Trash once KeymapShift is working. Both names use the same release preferences and the same single-instance lock.

For later updates, quit KeymapShift from its menu, replace the installed app with the new copy, and reopen it. Avoid running copies from both `~/Applications` and `/Applications`; keep the copy to which you granted permissions. Settings, learned words, and exceptions remain local. If macOS requests access again, review the installed app in the Accessibility pane.

Release updates retain `com.dmvishnyak.typeswitch` and the same Developer ID team. Development builds use a separate **KeymapShift Dev.app** with their own permissions and preferences. Do not replace a release with a development or preview build. macOS binds permission grants to the app's signing requirement, not just its name. If an old development build used the release's identity, changing to Developer ID can require one repair: quit KeymapShift, remove its stale Accessibility entry with `−` in System Settings, add the release copy shown in Finder with `+`, enable access, and relaunch. Merely toggling a stale entry may leave the old signing requirement in place. This repair cannot be performed automatically by the app.

To uninstall, quit KeymapShift, remove its permissions in System Settings, and move KeymapShift.app to the Trash. Removing the app does not erase local preferences or optional diagnostics.

The app has no network client, account, telemetry, clipboard collection, or runtime dictionary download. License notices are included inside KeymapShift.app → Contents → Resources → Legal. Source and verification limits are documented at [the repository](https://github.com/ywdagency/keymapshift).
