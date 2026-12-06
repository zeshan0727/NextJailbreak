"""Static regression guards for the shared Module Glass renderer (not device tests)."""
from pathlib import Path
s=Path(__file__).with_name("Tweak.m").read_text()
p=Path(__file__).with_name("generate_preferences.py").read_text()
assert "MGBrightnessDetachAll" not in s
assert "MGBrightnessDetachOverlays" not in s
assert "MGSharedStates=[NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory]" in s
assert "MGPruneSharedStates()" in s
assert "MGRenderSharedSlider(controller,root,mapped,source)" in s
assert "MGFindNativeFillHost(slider,&host,&anchor)" in s
assert "MGCompactTileForView(root)" in s
assert "BOOL expanded=NO;" in s
assert "st.image.layer.mask=nil;" in s
assert "host=expanded ? slider.superview : root" not in s
assert "MGNativeEffectiveAlpha(slider)<0.05" in s
assert "MGNativeRectFits(scope,node)" in s
assert "MGRecoverNativeCompactState(st" in s
assert "other.root==root ||" not in s
assert "if (MGSizeLooksExpanded(root.bounds.size)) return nil;" in s
assert "if ([view isKindOfClass:MGSharedSliderImage.class]) continue;" in s
assert "MGGlobalTransitionQuarantine=NO;" in s
assert "os_log_create(\"com.nextsolution.nextaura.cc-module-backgrounds\",\"lifecycle\")" in s
assert 'switch("Debug Logging", "CCModuleDebugLogging", False' in p
assert "MGInstallLocalHook(sliderClass,@selector(didMoveToWindow)" in s
assert "&& !expanded" in s
assert "MGRecoverCachedPhotos(@\"compact-grid-refresh\")" in s
assert "MGApplyControllerAtTile(owner,source,tile,slot)" in s
assert "MGInstallLocalHook(gridView,@selector(didMoveToWindow)" in s
assert "host.bounds.size.height<=1" in s
print("Compact grid recovery source invariants passed.")
