// main.swift
// Camera Helper Window
//
// Entry point of the application.
//
// Responsibilities:
// - Create the shared NSApplication instance.
// - Register the ApplicationController as the application delegate.
// - Configure the app as an "accessory" (background) application.
// - Start the main run loop.

import AppKit

// The application intentionally has no Dock icon and no regular main window.
// It runs as a small background helper and only shows the preview when needed.

// Obtain the singleton application object provided by AppKit.
let application = NSApplication.shared

// The controller owns the whole detection and preview logic.
// It must be kept alive for the lifetime of the app, which is guaranteed
// because it is stored in a top-level constant.
let controller = ApplicationController()

// `.accessory` hides the Dock icon and the menu bar, but still allows
// the app to display windows (our floating preview).
application.setActivationPolicy(.accessory)

// Hand lifecycle events (launch, terminate) over to the controller.
application.delegate = controller

// Start the event loop. This call does not return while the app is running.
application.run()
