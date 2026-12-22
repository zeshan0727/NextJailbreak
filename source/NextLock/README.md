# NextLock 1.2
One engine (`Tweak.m`) and one drawing view (`NLCanvas`) shared by the Lock Screen, the Settings preview and the Arrange screen.
Apple's clock is never restyled: it is masked while a custom one is on. `NLConfig` holds every setting and default.
`ci/verify.py` checks the DEB; `ci/simulate.sh` runs the engine and settings in the iOS Simulator.
`NLLook.c` draws the 3D styles in plain C from the shape of the letters; `NLLookArt` turns text into those pictures and keeps recent ones.
