# Patient app — Figma flow audit, 16 November 2026

Source: [CH7 Final Design](https://www.figma.com/design/WOlrrPfQ0iQVWfxDpidCqv/CH7---Final-Design). All nine patient sections were inspected in the Safari exports made on 16 November. Journal/History were also visible live; subsequent navigation in Safari stalled on “Loading”. The exported frames, not the older screenshots in chat, are the comparison baseline. Doctor app and animations are outside this audit.

This inventory distinguishes a working local flow from clinic/ML integrations that do not exist yet. A visual frame does not authorize fabricating a clinic connection, analysis result, or completed activity. “Implemented” below means a reachable code path; the validation section separately identifies automated and physical-device coverage.

## 1. First visit — node 5434:143274

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| Welcome | SetupFlowView.welcome, Get Started | Implemented; native back-button space remains reserved |
| Purpose / medical limitation | purpose, care-team illustration, Continue | Updated 17 Nov: Figma heading/body only; removed the extra implementation-status paragraph |
| What we record | overview, three information rows | Implemented |
| Privacy Policy overlay / Got it | policy link on overview opens TermsView sheet | Fixed in this audit; actual local-storage policy replaces unsupported clinic-sharing claims |
| Agree & Continue | overview consent persisted with timestamp | Fixed: no extra privacy step; unfinished old privacy page migrates to overview |
| Doctor code, empty | profile setup | **Integration gap**: replaced by working local profile form; no clinic endpoint/contract |
| Doctor code, invalid | no fake code validation | **Integration gap**: requires clinic code service |
| Profile connected / summary | profileReady with real local name/DOB | Adapted: “Profile ready”; does not claim doctor linking |
| Connect vest / permission explanation | vest → VestSourcePicker → BluetoothConnectionView | Implemented; Demo and Wi-Fi options intentionally retained |
| Native Bluetooth permission | CoreBluetooth-triggered iOS permission | Implemented; physical-device verification required |
| Bluetooth denied | permission guidance, Open Settings | Implemented; Demo remains usable |
| iPhone Settings Bluetooth page | UIApplication.openSettingsURLString | Native OS destination; cannot reproduce or toggle system setting inside app |
| Bluetooth off / control centre guidance | BluetoothConnectionView help sheet | Implemented with provided artwork |
| Searching | actual discovery state and guidance | Implemented; no invented device |
| Vest found | actual discovered-device confirmation sheet | Implemented; Connect / not-my-vest |
| Connected | actual link-ready state | Implemented; not entered solely because discovery succeeded |
| Notification permission / Not Now variants | notifications + native permission | Implemented; refusal does not block onboarding |
| One-check reminders | reminders follows actual recording plan | Implemented |
| Two-check reminders + journal | First check / Second check / Nightly Journal in a single group | Updated 17 Nov; native time pickers, persisted values, child name from the profile |

## 2. Home — node 5434:144970

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| Default ECG card | HomeView, fully tappable main card | Implemented; shadow separates white artwork from background |
| Morning reminder / previous result | scheduled check copy from actual plan and history | Implemented |
| Evening check | same ECG action with actual remaining schedule | Implemented |
| No check today | next recording day | Implemented |
| Done for today | completed count and next day | Implemented; can still record |
| Doctor follow-up banner | actual saved follow-up state, details, dismiss | Implemented; no ML result invented |
| Evening journal banner | persisted reminder time and per-day dismiss | Implemented |
| Symptoms and Journal cards | exactly two secondary actions in main ScrollView | Implemented; own entry flows |
| Native tabs / separate emergency / profile | MainTabView; profile only on Today | Implemented; native Liquid Glass chrome |

## 3. Getting ready — node 5434:146642

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| Connected, all contacts ready | GetReadyView / SignalCheckRows | Implemented; actual readiness gates Start |
| Missing electrodes | yellow action-required panel, actual failed contacts, retry | Implemented; Start disabled |
| Disconnected | pink connection guidance, settings/reconnect | Implemented; Start disabled |
| Calm/rested and duration | source-specific preparation copy | Implemented; demo duration is intentionally shorter than prescribed real check |

## 4. Recording — node 5434:146751

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| Start / 10:00 | SessionView timer and progress | Implemented; uses selected duration |
| 7:30, 2:30, 0:30 progress frames | same live recording state, rising water | Implemented; no separate hard-coded screens |
| Movement attention | session movement event → warning | Implemented |
| Stop | cancel confirmation and return | Implemented |
| Lost connection | disconnected illustration and instructions | Implemented |
| Start again / Back to Today | retry preparation or close flow | Implemented; interrupted attempt is not silently labelled complete |
| Comparing / completion loader | persistence / analysis lifecycle | Adapted: saving or real analysis state; no pretend ML comparison |

## 5. Results — node 5434:147122

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| All looks good | explicit built-in demo result | Implemented for demo only; labelled “Demo · no ML analysis” |
| Changes detected | supported saved/legacy analysis result presentation | Analysis UI exists; **real classification blocked on ML integration and validation** |
| Where it looked different | only actual saved findings | No generated medical highlight on unanalyzed ECG |
| Unable to determine | saved `.unsure` result | Fixed in the follow-up: retry creates a fresh attempt and retains the previous ECG; capture-only/model-unavailable stays “Recording saved” |
| Add symptoms / notes | shared NoteSignFlowView from result, recording detail and diary edit | Fixed in the follow-up: staged edits with Cancel/Save, shared saved outcomes and persisted ECG/diary association |
| See full recording, usual | full signal with four-second rows | Implemented from persisted samples |
| See full recording, changes | findings-aware representation where available | Requires actual findings; not fabricated for capture-only records |
| Next check / Done | schedule-driven next date, return Home | Implemented |

Exact result ECG illustration assets are still represented by the existing native ResultIllustration. They need original exports; Safari did not finish loading for additional export in this pass.

## 6. Symptoms — node 5434:147766

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| Empty symptom sheet | NoteSignView, save disabled | Implemented |
| One / multiple selected | selectable tile state, notes/time | Implemented |
| Notes keyboard / long text | scrollable form with native keyboard | Implemented |
| When it started | actual date/time; ongoing and context retained | Implemented; historical entries are not routed as current emergencies |
| Symptoms logged | aqua gradient, centred title, white summary pill, next check | **Fixed**: mild/finished symptoms now use this outcome instead of legacy ECG offer |
| Done | dismiss to caller, saved entry remains | Implemented |
| Log Another | clear unsaved form, retain first saved entry | Implemented |
| Check with your doctor | yellow outcome, care-team action, linked Record a Check Now | **Fixed**: distinct outcome without analyzer-dependent “Symptoms saved” copy |
| Go to hospital now | red outcome, call action and Back to Today | **Fixed**: distinct outcome; no recording offer delays emergency action |
| Summary content | exact user-selected symptoms/note | **Fixed**: inferred note keywords affect routing but are not displayed as user-selected symptoms |

Existing symptom tiers and ongoing/past logic are unchanged. The ninth supported symptom and optional context remain; clinical copy is marked as draft awaiting care-team review. Doctor illustration uses the supplied asset. Exact clipboard/hospital exports were unavailable; these two illustrations currently use native symbols in the matching circular treatment, not screenshot crops.

## 7. Activity journal — node 5434:149468

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| Empty / populated list | JournalView compact activity rows | Implemented |
| Swipe Edit/Delete | native swipe actions and explicit detail editor | Implemented |
| Add activity | editable preset chooser, compact note/time sheet, full editor for custom activities | Updated 17 Nov to second-version Figma; arbitrary names supported |
| Edit activity | labelled activity, date/start, optional end, notes | **Fixed**: removed ambiguous confirmation toggle and unlabelled rows |
| No end time | add/remove optional end | **User-requested override** to Figma; supported in manual and voice flows |
| Repeat: Never/day/week/2 weeks/month/year | ActivityRepeatPicker | **Added** |
| Custom Repeat: frequency/every/Done | native picker + interval sheet | **Added**; positive bounded interval |
| Repeated activity occurrence | “To review” draft in journal | **User-approved semantics**: never an automatic historical fact; review & save required |
| Skip / stop recurrence | pending-draft swipe actions; Never in editor | Added; persisted; notes/symptoms never copied into new occurrences |
| Voice listening | own journal microphone, transcript, elapsed time, Stop | Implemented; speech uses on-device Apple recognition |
| Voice review | activity cards, edit/delete, What you said, Record Again | Implemented |
| Missing / ambiguous time | explicit start-time picker | Fixed; required start, optional end |
| Add unrecognized activity | Add activity in voice review | Added; cancel does not create an empty invalid draft |
| Save reviewed activities | real entries plus original transcript | Implemented; sample-transcript UI test does not prove live acoustic recognition |

Recurring suggestions live in the existing preferences payload, including skipped dates and confirmed entry IDs. Old archives decode without the optional templates field. No SwiftData schema migration is needed. Monthly/yearly dates that do not exist are skipped, not shifted to another date.

## 8. History — node 5434:149946

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| Weekly strip / selected day | HistoryWeekStrip | Implemented |
| Previous / next week arrows | keep selected weekday, update visible entries | **Added**, alongside swipe |
| Today with checks remaining | daily counts and actual recording status | Implemented |
| Past-day recordings / activities / symptoms | compact chronological group and details | Implemented |
| Empty day / Back to Today | empty state + return action | Implemented |
| Calendar month / prev-next | separate toolbar calendar sheet | Implemented |
| Completed / partial / changed / missed markers | DayCompletionState summary and legend | Implemented; completion is not a normal ECG claim |
| Select calendar day | returns selected week and populated/empty timeline | Implemented; the blank date-detail placeholder in Figma is not reproduced as a dead end |
| Filters / edit / linked ECG | retained working app controls | Deliberate useful additions |

## 9. Profile and patient data — node 5434:150782

| Frame/state | App destination and behaviour | Assessment |
|---|---|---|
| Child header / name / DOB | ProfileView | Implemented |
| About: condition / doctor / hospital | local profile and care contacts | Adapted: editable local data, not falsely clinic-locked |
| Prescribed frequency/duration | plan summary and local plan editor | Adapted: retain existing local workflow until clinic integration |
| One / two reminder times | ReminderPickers from actual plan | Implemented |
| Journal reminder | JournalReminderPicker | Implemented |
| Vest help | VestHelpView | Implemented |
| Privacy Policy | TermsView | Implemented with truthful local policy |
| Delete All confirmation | existing destructive confirmation | Implemented on both profile and data screen |
| Native passcode / authentication | LocalAuthentication device-owner policy | **Added** when device authentication is configured; system owns this UI |
| Deleted / Done | DataDeletedView → empty onboarding | **Added**; old data remains deleted after relaunch |

Authentication is skipped only for isolated DEBUG UI tests. Without a configured device passcode, the explicit destructive confirmation remains the gate. Real-device authentication and cancellation still need a device pass. Deletion failures retain the existing storage-error reporting rather than claim success.

## Verification and remaining dependencies

Validation completed on iPhone 17 Pro / iOS 27.2 Simulator. Tests use the isolated simulator/test database; no personal application data or emergency calls are used.

- Build and test run `/tmp/baymo-flow-final.xcresult`: 18 UI scenarios and 7 focused unit tests passed. Coverage includes the three symptom outcomes, linked recordings, journal voice review/editing, optional end time, recurring drafts, calendar navigation, Home accessibility, recording interruption, local setup, deletion/reset, and persistence after relaunch.
- Final follow-up `/tmp/baymo-flow-visual.xcresult`: 4 UI scenarios and 3 recurrence unit tests passed on the final code. This rechecked the revised consent sequence, full-screen symptom outcomes, recurring drafts, and baseline versioning/reprocessing. Across the two successful runs, 19 distinct UI scenarios passed.
- The earlier broad run found a month-boundary recurrence bug and an outdated empty-state assertion; both were corrected and their affected tests rerun successfully. It is not reported as a clean full-suite run.
- Final screenshots of symptom outcomes, recurring drafts, onboarding, activity editing and calendar were reviewed. A local gallery of 38 captured states is available at `/tmp/baymo-design-preview/index.html`.
- `git diff --check` passed. Doctor app and vest simulator sources were not changed.

Still requires external implementation or a real device:

- Doctor-code service, linked patient/care-plan retrieval, and clinic data sharing.
- Real ML package, clinical validation/approved wording, genuine normal/change findings.
- Original clipboard/hospital/result illustration exports once Figma loads again.
- Physical Bluetooth discovery/pairing, real acoustic speech, notification delivery, native authentication and OS permission denial/recovery.

These are explicit gaps/adaptations, not completed screens hidden behind nonfunctional buttons.

## Follow-up: post-recording and emergency consistency

The initial audit missed active legacy UI in `ResultView` and `EmergencyView`. This follow-up replaces those paths rather than treating their presence in code as design conformance.

- Result, saved ECG details and diary editing now open the same staged symptom form. Cancel discards edits; Save persists the diary/ECG association and metadata together. Reopening the same linked entry updates it instead of adding a duplicate. Signal samples and recording scheduling context are unchanged.
- Symptom outcomes share the same layout from Home and after ECG. After an ECG, the doctor-contact outcome does not offer another recording; Done returns to the recording, and Back to Today exits the completed flow. Historical diary editing returns to its caller.
- The global emergency destination and emergency symptom outcome share `EmergencyView`: red gradient, central illustration slot, urgent contact action and explicit return. Removed the legacy first-aid carousel, which contained placeholder text, and the duplicate result warning sheets.
- See Full Recording now opens the full saved trace directly; the extra legacy detail-screen hop is removed. Metadata, export and symptom editing remain reachable through the information button. Signal rows use m:ss labels and the same grouped paper treatment as the reference.
- Result screens use the Figma hierarchy (outcome, symptom action, full recording, next check, Done). `.unsure` has a working Try Again / Back to Today path. Existing clinical routing is retained: the old `.abnormal` urgency policy still requests urgent help until replaced by care-team-approved rules; this is an explicit difference from Figma, not a new medical rule.
- Demo and capture-only results remain labelled; no real model result is fabricated. Missing original result/hospital artwork remains an asset gap because Safari still stalls on Loading.

Follow-up validation on iPhone 17 Pro / iOS 27.2 Simulator:

- `/tmp/baymo-post-recording-verified.xcresult`: 23 unit tests and all 5 selected UI scenarios passed. Covers atomic persistence/reopening without duplicates, cancellation, all three symptom outcomes from both entry points, result variants, emergency and retry with the saved recording retained.
- `/tmp/baymo-post-recording-trace.xcresult`: both affected UI scenarios passed after the direct full-recording navigation change; interruption/restart, editing and deletion were rechecked.
- `/tmp/baymo-post-recording-footer.xcresult`: all three result variants and retry passed after adding a native material background behind the pinned actions, preventing readable content from overlapping the buttons.
- Final screenshots reviewed; 21 captured states are available at `/tmp/baymo-post-recording-preview/index.html`. Figma comparisons use the section exports captured earlier on the same day; the live Safari file remained on Loading.
- `git diff --check` passed. No physical-device or emergency-call verification was performed. Changes remain local.


## Follow-up — 17 November 2026

Re-read the live Figma nodes through the connector: onboarding `5434:143419`, `5434:143633`, `5434:144465`, `5434:144614`; daily activity second version `5541:3686`, `5549:17393`, `5549:5344`, `5549:16348`, `5549:5463`; symptoms `5434:169339`.

- Medical explanation now has only the designed heading/body. The demo-code profile and device-source choice remain functional; no real clinic connection is implied.
- Reminders use the actual number of checks, native time controls and the child's profile name. The copy does not attribute the locally configured plan to a doctor. Notifications describe the implemented ECG and journal reminders, not unimplemented doctor-review updates.
- Home's default action heading is “Start ECG check”; completed-day status remains “Done for today”.
- Daily activity uses the second-version light background, microphone card, saved rows, Add Activity, and OK. The catalog offers predefined activities and a custom editor. A preset opens a compact note/time sheet; More details preserves optional end time, symptoms and repeat drafts. Custom activities still use the full editor.
- User instruction overrides the symptom mockup's “Something else”: the shared symptom grid uses “I'm worried”, including its accessibility label. Clinical routing remains unchanged.
- UI prompts and demo voice examples use the profile name. The Ish demo profile is still a fixture; existing free-text notes are never rewritten when the child is renamed.


### Daily activity and demo follow-up (17 November)

The user selected section `5549:20070` explicitly. Quick activities and its separate editor have been removed. Add activity now uses the Daytime / Nighttime / Other catalog. Selecting an activity opens the short note/time sheet; Save returns to the catalog with its logged time, and Done returns to the journal. Per the latest user instruction, Set default entries and default draft rows are removed. Add new activity is always visible in the catalog footer; custom names and saved entries persist. Optional end time and recurring drafts remain available under More details.

Recording Complete (`5434:146896`) now uses the existing matching MotherProcessing asset, centered title and removal guidance, with no Stop toolbar during completion. The comparing copy is limited to the scripted Demo vest; capture-only real/external sources say the ECG is being saved. Demo settings expose a result independently from recording problems. The live Demo menu injects movement, sensor loss, disconnect and recovery. Scripted comparisons are stored with the generated demo baseline and the `demo-fixture/1` marker; imported/device recordings never receive the chosen demo result.

Onboarding doctor-code node `5434:143677` is implemented as six cells over one native input. 123456 creates the Ish demo profile without manual name/date entry. Invalid codes stay on the input screen; no real clinic connection is claimed.

Validation: `/tmp/baymo-final-v5.xcresult` passed 39 selected unit tests and both final UI scenarios (invalid/valid demo code, Ish profile and journal after relaunch; custom activity without an end time and catalog persistence). `/tmp/baymo-code-journal-v3.xcresult` also passed the live movement/disconnect scenario and both scripted result choices with the Recording Complete screen. Final screenshots were inspected in `/tmp/baymo-final-v5-preview`; `git diff --check` passed. No physical vest, physical iPhone, or real ML inference was tested in this pass.


## 18 November 2026 — result guidance, artwork and motion

Source: the new right-hand result section **5. Result Screen** (`5642:16985`) on **✅ Final design (DO NOT CHANGE)**. Result references: Changes detected `5642:17488`, All looks good `5642:17452`, Unable to determine `5642:17421`.

- Changed ECGs use doctor-review guidance with a separate warning-sign paragraph. The status itself maps to `contactDoctor`; a linked emergency symptom still escalates to `getHelpNow`. No triage threshold or model output was changed.
- Result hierarchy, action cards and retry guidance follow the new references. Patient names remain data-driven. Demo/capture-only provenance remains visible, and retry never deletes the saved ECG.
- Result, logged-symptom (`5440:181789`) and hospital (`5440:182036`) artwork use isolated vector exports rather than substitute SF Symbols. The unanalysed real-capture state intentionally keeps its save icon rather than a success mark.
- Added the eight remaining authored illustration timelines; see `illustration-motion.md`. Reduce Motion and off-screen/inactive playback handling are shared across all ten illustrations.
- The other new right-hand groups (first visit `5633:4080`, Home `5642:11125`, preparation `5642:15183`, recording `5642:15867`) are identified but are not claimed as fully reconciled by this scoped result/artwork/motion update.

Validation: `/tmp/baymo-new-results-v4.xcresult` passed four selected unit tests and five UI scenarios: all ten local animation bundles, ECG/symptom urgency separation, onboarding and journal persistence, scripted results and Recording Complete, retry preserving history, post-ECG symptom outcomes/emergency, and saved-recording editing. Reviewed the animation snapshots at four times and the result/symptom/emergency screenshots. The changed-result recording action includes the existing saved-signal findings; it does not invent ML highlights. Physical-device behaviour and real emergency calls were not tested.

Final screenshot review added an opaque background behind pinned result actions so scrolled card text cannot show through beneath Done. `/tmp/baymo-new-results-v6.xcresult` passed both scripted outcomes and Recording Complete after that adjustment. An intermediate rerun attempted Start Recording before the transition completed; the UI test now waits for the button to be hittable as well as enabled. `git diff --check` passed. Changes are local, not pushed.

## 18 November 2026 — remaining right-hand frames

Live references on the same Final design page: First visit `5633:4080`, Home `5642:11125`, Preparation `5642:15183`, Recording `5642:15867`, Full Recording `5642:16986` / `5642:17206`, and the newly added Log symptoms section `5653:5346`. Each screen/state was read through design context with its reference screenshot.

- Home: date typography, pale layered hero, illustration proportions, first/next/completed-check content, follow-up and evening-journal banners, two scrolling shortcuts. The whole ECG hero stays tappable; completed checks no longer show an arrow. Native tabs, separate emergency action and profile placement stay intact. The user's **Start ECG check** wording overrides **Record ECG** in the reference.
- First visit: centered welcome/medical explanation, grouped collection/notification rows, in-content privacy card, six-digit code, new child-profile illustration, reminders and connection illustrations. Code **123456** still creates the local Ish demo profile; copy does not claim a clinic connection or prescribed plan retrieval.
- Bluetooth: introduction/denial, powered-off guidance sheet, searching instructions, real discovered-device confirmation, connected illustration and native Settings routing. Choosing the on-phone Demo vest or Wi-Fi simulator remains an intentional extension to the hardware-only mockup. A disabled radio never becomes connected just because the user taps Continue.
- Preparation: white ready card with electrode status below the diagram; amber missing-contact card and red disconnected card with the exported red connection-loss illustration. Recording remains gated by actual source readiness.
- Recording: larger countdown, smooth existing water fill, Almost done state, calm pill, movement warning, white recovery cards and Record Again / Back to Today. Existing automatic restart on signal recovery is retained and explicitly disclosed; Record Again provides the manual route. Demo status and genuine source errors remain visible.
- Full recording: four-second strips, compact grid, shared date/status/duration header, and labelled amber ranges derived from available saved-signal findings. No sample artwork, fabricated timestamps or assumed ML highlights are displayed. Capture-only entries remain unanalysed.
- Symptoms: eight designed choices/order/icons, Add notes expansion, conditional note field for I'm worried, pinned start time and Save, consistent logged/contact/emergency outcomes. Previously saved Fever selections remain editable. Optional ongoing/activity/medicine context remains expandable; clinical routing and persistence are unchanged.
- Newly exported static artwork: `ChildProfileConnected` (`5642:8241`), `VestConnectionLost` (`5642:15797`) `VestConnectedNew` (`5642:9532`), and `VestFront` (`5642:15458`). These replace the changed illustrations; existing authored motion remains for the illustrations that still match.

The new right-hand area contains no replacement journal/history/profile sections. Those established flows are retained. Real doctor-code service, physical BLE permissions/pairing and real ML remain separate integration work, not implied by matching their mockup screens.

Validation: `/tmp/baymo-right-v2.xcresult` exercised all 15 selected UI scenarios. Its two failures were resolved in `/tmp/baymo-right-v3.xcresult`: the Emergency test now locates the designed in-page heading, and the live Demo menu is isolated from countdown redraws. That rerun passed all five selected UI scenarios and 40 unit tests for Home scheduling, recording states and findings. The combined successful coverage includes onboarding/privacy/code/profile/journal relaunch, Home’s scrolling shortcuts and completed checks, native tabs/calendar, enlarged text, connection/readiness failures, manual and scripted recording interruptions, demo results, full saved ECGs, and shared symptom save/edit/urgent outcomes. Reference screenshots and test attachments were visually reviewed. Real BLE pairing and real phone calls were not executed.

Final verification: `/tmp/baymo-right-v4.xcresult` passed both Home and onboarding end-to-end scenarios after the final spacing, native symptom icon and notification crop adjustments. The updated notification fallback was exported from `5642:10399` so Reduce Motion also uses the new banner. The final simulator build passed (`/tmp/baymo-right-final-build.log`), and `git diff --check` passed. Selected screen previews: `/tmp/baymo-right-final-preview.png`. Changes remain local; nothing was pushed in this pass.

## 18 November 2026 — optional notification permission

Onboarding now advances to reminder times after either authorization or denial. A refusal keeps reminders disabled; Not Now remains available and late permission replies cannot return the user to an abandoned step. Removed the denial-only dead end that kept re-requesting a permission iOS had already refused.

Validation: `/tmp/baymo-notifications-denied-v1.xcresult` passed both selected UI scenarios. The new regression test declined the actual iOS permission alert, retried with permission already denied, completed setup, and verified reminders remained off after relaunch. The existing Not Now/onboarding/journal persistence scenario also passed. `git diff --check` passed. No push in this pass.

## 18 November 2026 — dark appearance and remote integration

Doctor-code cells now use an adaptive background and explicit primary text, fixing white digits on a fixed light fill. The recording movement warning also uses an adaptive body background and dark text on its yellow header. Dark screenshots were reviewed for invalid/valid codes, onboarding, Home, symptoms, and the movement warning.

Merged remote `8a6210a`, including the bundled Core ML analyzer and saved-recording analysis UI. Resolved the single onboarding-purpose conflict by retaining the redesigned layout and placing the first-minute/on-device analysis explanation in Privacy Policy. This supersedes the earlier notes that real ML was not yet integrated. Model accuracy or clinical validity is not established by this UI/integration check.

Regenerated the project with XcodeGen; the model is compiled into the app. `/tmp/baymo-dark-merge-v1.xcresult` passed 39 unit tests (CoreMLWindowCheckTests, AnalysisWorkflowTests, HomeScheduleTests, SessionModelTests) and 3 UI tests (dark onboarding/code entry, movement warning/recording, notification denial/relaunch). The model-loading and checkpoint-output tests passed. Visual review: `/tmp/baymo-dark-review.png`. No unresolved merge markers remain; `git diff --check` passes. These changes are included in the main-branch delivery.

## 19 November 2026 — full-page audit, optional journal and illustrations

Rechecked the live Final design page, including all nine section inventories: First Visit `5633:4080`, Home `5642:11125`, Preparation `5642:15183`, Recording `5642:15867`, Results `5642:16985`, Symptoms `5653:5346`, Journal `5653:7304`, History `5653:8770`, Profile `5672:10423`. This supersedes the earlier note that no new journal/history/profile frames existed. History node `5673:24256` appeared in metadata but returned node-not-found when fetching its design; no visual match is claimed for that frame.

Changes from this review:

- Activity Journal: native grouped catalog, pill rows, top-right Add, compact custom-name sheet, quick logging sheet and persisted swipe-to-hide choices. Each tap adds a new occurrence; editing the latest occurrence is available separately. Hiding a catalog item never deletes saved entries.
- Journal fields are optional, including name, note, end time and symptom selection. Blank names use “Activity”; missing voice times use the save time on the selected journal day. Future or inverted time ranges no longer block saving; an inverted range shows a nonblocking explanation. Repeated activities remain separate persisted entries.
- Voice review can save without recognized activities or explicit times. Recognition uses Apple's on-device SpeechAnalyzer/SpeechTranscriber; activity extraction uses local English keyword and time-pattern rules, not a classifier model or LLM. Unknown wording remains in the editable transcript/note.
- Replaced reminder-times artwork, corrected care-team eyes and the notification banner mask, restored lower-arc crops, and added matching first-frame posters with pause/resume for all ten animation bundles. See `illustration-motion.md` for rendering details.
- Demo results no longer display the redundant general analysis-status card above the designed result actions. The demo label remains explicit; genuine unanalysed recordings retain their status explanation and full analysis details remain available.

Intentional differences retained: demo code/profile setup and device-source controls; user-requested “Start ECG check” and “I'm worried” copy; optional end times; local profile/care-plan editing and analysis/data tools. The Profile mockup's Doctor Sync still has no connected clinic service. Reminder-times artwork is static. These differences should not be presented as a pixel-perfect or complete backend implementation.

Validation artifacts: `/tmp/baymo-nov19-journal-v1.xcresult` (10 journal/template unit tests passed; 17 of 20 UI scenarios passed), `/tmp/baymo-nov19-final-v2.xcresult` (all ten animation bundles passed; onboarding, optional/repeated journal entries and relaunch passed), `/tmp/baymo-nov19-final-v3.xcresult` (the two remaining UI failures resolved: updated journal-title expectation and post-recording actions). Both initial failures were investigated; the post-recording issue exposed the redundant demo analysis card and was fixed in the app. Screenshots cover Home, journal/catalog/review, calendar/history, preparation, recording interruptions, outcomes and onboarding. No physical BLE device was exercised in this visual pass.

Final check: `/tmp/baymo-nov19-final-v4.xcresult` passed onboarding with the simulator appearance explicitly set to Dark; the `-AppleInterfaceStyle` launch argument alone had not changed the earlier snapshots. Reviewed the final arc crops, notification banner, reminder artwork and code contrast in dark mode, then restored Light appearance. All 35 asset-catalog entries reference existing files; literal Swift image names resolve. `git diff --check` passes. Existing localization edits were preserved unchanged. No changes were pushed in this pass.

## 19 November 2026 — calendar paging and refreshed styling

Rechecked live Figma History `5653:9088` and Calendar month `5672:13404`. Updated the gray weekday header, teal selection/completion markers, yellow change markers, plain month arrows, date typography, legend copy and rounded week-card shadow. The calendar sheet uses a solid adaptive background; History retains its clinical background.

Weeks and months now share native horizontal paging. Selection updates only when scrolling settles, removing the previous feedback loop between scroll position, selection and animated repositioning. Empty weeks remain swipeable. Week paging preserves the selected weekday; month paging only browses, and tapping a day selects it and returns to History. Arrow navigation uses the same pager. Month height reserves six rows to prevent layout jumps between five- and six-row months. Offscreen dates are hidden from accessibility, and day identifiers include the complete date.

Validation: `/tmp/baymo-calendar-v4.xcresult` passed three calendar unit tests and two UI scenarios covering swipes in both directions, arrow navigation, repeated arrow taps, month/day selection and Today. `/tmp/baymo-calendar-dark.xcresult` passed the swipe scenario with simulator appearance explicitly set to Dark. Reviewed screenshots in both themes, then restored Light. The first UI run exposed duplicate accessibility identifiers in adjacent month pages; the complete-date identifiers fixed both failures. Project regenerated with XcodeGen; existing localization edits remain byte-for-byte unchanged. No changes were pushed in this pass.

## 19 November 2026 — Baeni's comment attachments

Read all eight comments Baeni posted today, downloaded and visually reviewed all six attached screenshots, and checked their target frames against the local app. Comment threads were not replied to or resolved.

| Comment | Finding and local correction |
| --- | --- |
| [Calendar weekday color](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014642287) | Already addressed by today's calendar pass: gray weekday header, quieter labels and refreshed markers. |
| [Welcome crop and centering](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014645434) | Verified the restored full-width lower arc clips the artwork and removes the old straight bottom edge; artwork is centered within the shared illustration bounds. |
| [Care-team wave and eyes](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014646811) | Verified the earlier eye-mask repair and lower arc in the current onboarding screen and motion snapshots. |
| [Dark child profile face](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014648173) | The current SVG matches Figma's export, but native asset rendering showed a band across the face. Replaced the compiled SVG with a transparent high-resolution rendition preserving the original masks/filters; verified the band is absent in the app. |
| [Bluetooth wave and cut-off shadow](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014650300) | Lower arc was already restored. Removed the internal frame mask that clipped the alert shadow into a straight horizontal line; retained phone/finger masks and original motion. |
| [Notification cut off at top](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014654766) | Verified the earlier banner mask/aspect-ratio fix against the attached screenshot and current notification page. |
| [New reminder illustration](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014655194) | New phone/alarm-clock artwork was already added. The comparison exposed another SVG-rendering difference: its phone border was missing. Converted the unchanged source with the same filter-preserving renderer. This illustration remains static. |
| [Blurred vest illustrations](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014657874) | Replaced the small compiled SVG renditions and older disconnected bitmap with high-resolution transparent images. Original vectors are retained under `docs/illustration-sources`; sensor positions/status overlays remain dynamic. |

Validation: `/tmp/baymo-baeni-v1.xcresult` passed all ten bundled animation load/play/pause checks, complete onboarding and the two preparation-failure scenarios. `/tmp/baymo-baeni-v2.xcresult` passed Bluetooth-screen/demo flow and preparation recovery with added ready-state screenshots. Screenshots were compared with Baeni's attachments and current Figma frames. See `illustration-motion.md` for the reproducible asset-rendering command.

Final reminder-artwork verification: `/tmp/baymo-baeni-v3.xcresult` passed the complete onboarding scenario again. The final in-app screenshot shows the phone frame, alarm clock and notification intact. All asset-catalog references resolve, `git diff --check` passes, and the pre-existing localization edits remain unchanged. No push was performed.

## 19 November 2026 — follow-up comments

Rechecked the latest threads and their attachments against the current journal, recording and result screens. No comments were replied to or resolved.

| Comment | Change or decision |
| --- | --- |
| [Expand the voice transcript](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014671089) | Every new review opens “What you said” automatically. It remains collapsible; activity times and notes remain optional. |
| [Discard popup near the X](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014675015) | Attached the native confirmation to the close button instead of the entire form, so it opens from the X rather than floating over the middle of the form. Cancelling keeps the draft. |
| [Background behind Done](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014660466) | Removed the opaque footer backing. The result background now continues behind the native glass buttons and bottom safe area, including changed and unclear results. |
| [Live recording indicator](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014665635) | Added a native repeating pulse to the ECG symbol while recording. It stops in the background and respects Reduce Motion; text and layout stay stable. |
| [12- or 24-hour time](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014668780) | Existing native date formatting and time pickers follow the iPhone's locale/time preferences. No fixed clock format introduced. |
| [When the doctor should review](https://www.figma.com/file/WOlrrPfQ0iQVWfxDpidCqv#2014668076) | Question addressed to Ish, with no agreed timing in the thread. Existing clinical wording and urgency behavior remain unchanged pending that decision. |

Validation: `/tmp/baymo-new-comments-v1.xcresult` passed four UI scenarios: voice review/edit/save, cancelling and discarding a voice draft, recording/movement/normal result, and changed/unclear results. Exported screenshots verified the expanded transcript, close-button confirmation and continuous footer background. Native symbol animation respects Reduce Motion and active scene state. `git diff --check` passed. Voice input used the test transcript, not a physical microphone.

## 20 November 2026 — current preparation and recording sections

Reviewed current Figma contexts and screenshots for `5642:15183` (three Get Ready states) and `5642:15867` (eight recording states), plus Connect your vest `5642:8365`.

- Get Ready: smaller labelled vest, contact badge, compact disconnected/fault cards, fixed Start Recording footer. Removed source labels, duplicate instructions and the extra Check Again action. Live status continues to drive readiness.
- Recording: consistent timer position and two-digit countdown, Almost done, movement warning, and a single smoothly filling wave background. Removed the unused bottom action area.
- Interrupted: no Stop toolbar; compact artwork and recovery instructions with Record Again / Back to Today.
- Processing: current mother/child/phone-spinner illustration and text sizing. A real capture without ML says Recording complete / saving; it never claims a clinical comparison. The scripted UI-test comparison remains labelled as demo on its result.
- Connect your vest: illustration capped to available height; single Continue action on the initial permission explanation. Back remains available. Permission denial still offers Not Now.
- Preparation, recording, result and connection screens disable scroll bounce when content fits. Larger accessibility text can still overflow and scroll.

Validation: all 11 session states captured in `DesignStatesUITests/testRecordingFigmaStates`; bundled illustrations load, animate and pause in `IllustrationMotionTests`. Bluetooth packet tests cover late stopped status with fewer accepted samples than the nominal target, no readable samples, a missing stop acknowledgement, and a stale stop from the previous capture. The client re-reads the status characteristic while awaiting completion and limits this post-countdown wait to 12 seconds instead of 90. Missing or invalid data follows the retry path rather than inventing a result. Physical Bluetooth delivery between two iPhones still requires device verification.
