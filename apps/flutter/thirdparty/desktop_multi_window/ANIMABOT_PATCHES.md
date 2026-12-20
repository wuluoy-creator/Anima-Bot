# Anima-Bot patches

Vendored from desktop_multi_window 0.3.1 in the local pub cache. Upstream Apache-2.0 license is preserved in LICENSE.

- Add WindowController.close() and the native window_close handler on Windows. This allows the owner to destroy a secondary engine when Dart startup fails before its message receiver is installed. Replies precede deferred window destruction.

- Keep Windows child-engine attachment from taking keyboard focus while the window is hidden. Forward activation to Flutter content only when the window allows activation, so nonfocusable floating surfaces cannot trigger application foreground/background loops.
