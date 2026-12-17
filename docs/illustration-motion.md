# Animated illustrations

The animations are exported from the **Illustrations for animation** section of CH7 Final Design:

| Bundled resource | Figma source | App use |
| --- | --- | --- |
| `welcome` | [Updated welcome canvas, 5633:7159](https://www.figma.com/design/WOlrrPfQ0iQVWfxDpidCqv/CH7---Final-Design?node-id=5633-7159); original motion layers `5434:151362` | Welcome screen (`MotherWelcome`) |
| `checkECG` | [Check ECG, 5434:152241](https://www.figma.com/design/WOlrrPfQ0iQVWfxDpidCqv/CH7---Final-Design?node-id=5434-152241) | ECG card and vest instructions (`MotherVest`) |

The eight additional authored timelines were integrated on 18 November 2026:

| Bundled resource | Figma node | App use |
| --- | --- | --- |
| `profileConnected` | `5434:151499` | Demo profile ready (`ChildProfileReady`) |
| `notification` | `5434:151635` | Notification permission illustration (`NotificationPhone`) |
| `vestConnected` | `5434:151818` | Successful vest connection (`VestConnected`) |
| `bluetoothAllow` | `5434:151879` | Bluetooth permission (`BluetoothPermission`) |
| `careTeam` | `5434:151909` | Medical-advice onboarding and doctor-contact symptom outcome |
| `controlCenter` | `5434:152116` | Bluetooth control-centre instructions |
| `vestSearching` | `5642:9202` (updated bounds; original `5434:152184`) | Bluetooth and simulator discovery |
| `recordingComplete` | `5642:14466` (updated centred canvas; original `5434:152401`) | Processing the completed recording (`MotherProcessing`) |

The new right-side onboarding uses the static `ChildProfileConnected` and `VestConnectedNew` artwork in place of the earlier profile/connection illustrations. Their older motion bundles remain available; other listed illustrations still use authored motion. The notification banner is updated from `5642:10415`, keeping its original timeline and using the new screen’s curved crop.

The 19 November welcome update preserves the empty left layer in `5633:7159`. Its design canvas is 402.161835 × 407, with the visible artwork starting at x=71; the 81-point empty rectangle overlaps the artwork bounds by 10 points. The player retains those 71 points rather than trimming to the visible vectors, plus its existing shadow margins. The poster uses exactly the same enlarged canvas. The six motion tracks still match the original two-second loop; no hand/face coordinates or timing were changed.

The welcome screen bottom-aligns this wider canvas before applying its existing lower arc, so the smaller aspect-fit height does not expose the artwork's straight bottom edge. This alignment applies equally to the loading/reduced-motion poster and the live player.

### Static artwork with SVG filters

The profile, reminder and vest exports contain SVG masks and filter effects. The asset-catalog rendering produced a dark band across the child's face, softened enlarged vest artwork and omitted the reminder phone's frame. These five images now use transparent high-resolution PNG renditions of the unchanged SVGs, rendered with WebKit. Sources are kept in `docs/illustration-sources/`; the app still uses native `Image` for these static illustrations. `VestDisconnected` shares the current `VestConnectionLost` artwork at the same resolution.

To regenerate, run `swift scripts/render-illustration.swift docs/illustration-sources/ChildProfileConnected.svg ECG/Assets.xcassets/ChildProfileConnected.imageset/ChildProfileConnected@3x.png 630`. Repeat for `VestFront`, `VestConnectedNew` and `VestConnectionLost` with pixel width `1200`, and `ReminderTimes` with `900`; their asset entries use scale `3x`. Copy the resulting `VestConnectionLost@3x.png` to `VestDisconnected.imageset/VestDisconnected.png` when updating that shared artwork. The script preserves SVG geometry, masks, gradients and filters; it adds no shadows or image effects.

The Bluetooth permission artwork's internal `Frame` no longer masks its alert shadow at the frame's original 309-point height. The outer phone crop and animated finger/press layers remain intact, and its first-frame poster has been regenerated.

All bundles use the original two-second looping Figma keyframes. Illustrations without authored motion remain static. No prototype transition is inferred from the illustration timelines.

## Rendering and accessibility

`BaymoIllustration` selects the animation automatically for these asset names. It keeps the same layout height and does not intercept taps or expose decorative layers to VoiceOver. Reduce Motion uses a bundled first-frame poster with the same canvas and artwork as the animation. Scene inactivity and visibility changes pause the existing player rather than replacing it with a different image; detaching the player from its window also pauses playback.

`AnimatedIllustration` renders local SVG layers and CSS keyframes in a transparent, noninteractive `WKWebView`. This is a decorative renderer, not a web-based screen. SwiftUI still owns the screen, navigation and controls. The matching first-frame poster stays visible during loading and is the fallback after a content-process failure. After all local images load, the timeline is reset to frame zero and the player fades in before playback starts.

The resource folder is copied intact by XcodeGen. It needs no package dependency, server or network connection. CSP disallows network requests; navigation is restricted to the resource directory. SVG mask references are embedded as data URLs so local-file origin restrictions cannot hide masked eyes or other layers.

## Updating the artwork

Retrieve design context and motion context for the source frame, including the parent animation frame `5434:151361` when the child inherits timing. Export its SVG assets, preserve the structural/static-transform wrappers, masks, transform origins, keyframe offsets and easing. Keep paths local in `ECG/Resources/IllustrationMotion/<resource>/index.html`.

For same-colour vector fill-alpha tracks, animate the vector layer opacity instead of drawing a CSS background rectangle. The stage fits the illustration's render bounds into its allotted space. Preserve transparent margins needed by shadows and moving limbs.

Inline the SVG for the two Bluetooth-wave stroke-colour tracks so the animation targets the actual paths. For animated nodes with an exported layout transform, keep that transform in `--motion-layout-transform`; an inline `transform` would override the composed animation (the search spinner is a regression case). Static native-symbol artwork is exported in isolation as transparent SVG, avoiding the page backdrop included by preview exports.

Mask-only wrappers around moving fingers and spinners must occupy the artwork canvas. Their exported groups use `display: contents`, so an otherwise empty wrapper has no height. Preserve the phone mask's offset in that canvas (search: 45.01/31; completion: 260/91). Native-glass symbol exports can include the phone mask's full bounds; position the exported image inside its original control rather than shrinking the whole export to the symbol's frame.

Run `IllustrationMotionTests` to check all ten bundles, changing transforms, playback and pausing. It records five snapshots per timeline (0, 450, 1200, 1800 and 1999 ms) for visual review of masks, blinking, hands and clipping. Run the post-ECG symptom UI scenario when changing shared form controls.

## 19 November 2026 — masks, crops and stable transitions

- Reviewed all ten motion bundles at 0, 450, 1200 and 1999 ms, including masks, blinking and phone overlays.
- `careTeam`: removed misaligned redundant eye masks. Open and closed eyelids now use complementary opacity on the authored blink keyframe times, so neither clipped fragments nor overlapping eyelids remain. Original eye vectors and transforms are retained.
- `notification`: removed the redundant mask clipping the top of the notification. Restored the banner aspect ratio and icon position; its authored scale/translation animation is unchanged.
- Welcome, medical-advice and Bluetooth-permission artwork now share the same lower-arc shape as the notifications screen. Welcome and care-team artwork extend below the crop to avoid exposing their original straight bottom edge.
- Every motion bundle includes a transparent `poster.png` rendered at time zero. Keep this poster in sync whenever its HTML/SVG source changes.
- The reminder-times screen uses the current phone/clock vector from Figma `5678:17989` (`ReminderTimes`). This replacement illustration is currently static; the ten existing authored motion bundles above remain animated.

## Care-team blink alignment — 19 November 2026

Checked the updated `5633:7642` illustration and its nine motion tracks. The mother's closed eyelids and skin-colour underlay previously used `scaleY(-1) rotate(170.29deg)`, whose off-diagonal matrix signs are opposite to the open-eye layer. They now share the open-eye matrix, so the tilt and eye positions remain consistent throughout the blink. Vector paths and the authored two-second timing are unchanged. The first-frame poster is regenerated, and snapshot coverage includes 1800 ms to capture the mother's fully closed eyes.

## Uncropped reminder and vest-search artwork — 19 November 2026

- Re-exported `5678:17989` at its corrected 223 × 219 bounds. `ReminderTimes.svg` and its 3× PNG retain the phone border, shadows and clock feet; the reminder illustration remains static.
- Re-exported `5642:9202` at 320 × 250, including the clear margins above the Bluetooth waves and below the hand. The search player embeds the unchanged exported SVG geometry and masks, with its two existing authored motion tracks applied to the wave and spinner. `docs/illustration-sources/VestSearching.svg` preserves the original export; the first-frame poster matches the new bounds. Both connection screens use aspect-fit rendering of this shared bundle.

Validation: all ten motion bundles passed their playback/pause checks and five frame captures; onboarding and the Bluetooth-to-demo-recording scenario passed. Reviewed the reminder screen and vest-search animation frame captures, and confirmed both connection views use the shared aspect-fit player without additional cropping. The latter test now locates the native History tab by its tab-bar label instead of an obsolete accessibility identifier.

### Bluetooth permission artwork (20 November 2026)

`BluetoothUnavailable` comes from Figma `5642:8509` inside the Bluetooth-not-allowed screen `5642:8501`. The original SVG is preserved in `docs/illustration-sources/BluetoothUnavailable.svg`; the asset catalog uses a WebKit-rendered PNG to preserve its masks. This neutral illustration is separate from the red connection-loss artwork used during recording.

`VestFound` comes from Figma `5642:9439`: the small angled vest with teal electrodes in the confirmation sheet. Source: `docs/illustration-sources/VestFound.svg`. It intentionally differs from the straight-on sensor-placement artwork.

### Centred completion artwork (20 November 2026)

`recordingComplete` now follows `5642:14466`: a 298 × 259 canvas with the artwork starting at x=61, preserving the intentional empty space on the left. Its six visible motion tracks retain the authored two-second timing (hand, thumb, eyes and mouths). The vest layer is absent from the current visible design export. The full-canvas fade is applied once, outside the moving parts, so it does not clip or drift with the hand or face. The phone uses the exported checkmark vector. `docs/illustration-sources/RecordingComplete.svg` preserves the reference export; the loading/Reduce Motion poster has matching bounds.

## 20 November 2026 — recording processing

`recordingProcessing` uses the current processing illustration `5642:16807` inside screen `5642:16013`. It retains the child's vest, phone spinner, six authored animation tracks, and the 340.603 × 406.86 canvas. `MotherComparing` selects this resource; the previously centered `recordingComplete` artwork remains separate. A time-zero poster supports Reduce Motion. The resource is bundled locally with no runtime Figma requests.
