import Flutter
import Foundation
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    excludeDocumentsFromBackup()
    excludePreferencesFromBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Keeps the SQLCipher database and plaintext entry_images out of iCloud
  /// and computer backups, matching Android's data extraction rules.
  private func excludeDocumentsFromBackup() {
    guard let documentsURL = FileManager.default.urls(
      for: .documentDirectory,
      in: .userDomainMask
    ).first else { return }

    do {
      var resourceValues = URLResourceValues()
      resourceValues.isExcludedFromBackup = true
      var mutableURL = documentsURL
      try mutableURL.setResourceValues(resourceValues)
    } catch {
      NSLog("Could not exclude Documents from backups: \(error)")
    }
  }

  /// Keeps app preferences (display name, purged entry ids) out of iCloud
  /// and computer backups, matching Android's data extraction rules.
  private func excludePreferencesFromBackup() {
    guard let libraryURL = FileManager.default.urls(
      for: .libraryDirectory,
      in: .userDomainMask
    ).first else { return }

    let preferencesURL = libraryURL.appendingPathComponent(
      "Preferences",
      isDirectory: true
    )
    do {
      try FileManager.default.createDirectory(
        at: preferencesURL,
        withIntermediateDirectories: true
      )
      var resourceValues = URLResourceValues()
      resourceValues.isExcludedFromBackup = true
      var mutableURL = preferencesURL
      try mutableURL.setResourceValues(resourceValues)
    } catch {
      NSLog("Could not exclude Preferences from backups: \(error)")
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
