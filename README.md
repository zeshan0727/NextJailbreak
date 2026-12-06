# ScreenshotFrame 1.1.4 — Next Jailbreak
RootHide iOS 16+ test. Offline 18 device models. Frames new screenshots and screen recordings in the corresponding Photos smart albums. The MP4 export starts after native recording is saved, uses a static vector overlay, retains audio tracks, caps display width at 900 pixels and frame rate at 60 fps, and renders transparent backgrounds as black. Only one video export runs at once. Keep Both is the safe default. Framed Only requests deletion of the exact source asset after the new asset has committed successfully; iOS may require confirmation or deny deletion. Older media is not processed. Native screenshot thumbnails remain unmodified. Test portrait/landscape, sound, rapid captures, settings, output modes, and video export on the target device. No video or deletion functionality has been device tested.

1.1.4 adds an iOS 16 recording identification fallback using recording-specific asset flags, selector and ReplayKit filename. Settings display the latest export status. Runtime testing is still required.

1.1.4 removes Core Animation from the video compositor following an iOS 16 SpringBoard SIGABRT at CALayer.setFrame. A Core Image custom AVVideoCompositing implementation renders onto output pixel buffers without layer transactions. Device export verification remains necessary.

1.1.4 removes synthetic Dynamic Island and notch overlays from screenshots and videos to preserve native captured content. Outer device frames and the SE home button are unchanged. The 1.1.3 Core Image video engine is unchanged.
