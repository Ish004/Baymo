# Baymo — project context for Claude

Read this before working in this repo. It holds what the team has decided so far, so a new session doesn't start from zero.
Last updated: 20 Nov 2026. It's based on the project's research, meeting notes and decisions from September to November 2026.

**This file holds the current rules.** For the full history, read `PROJECT_HISTORY.md` in the same folder whenever you need the reason behind a decision, or before building anything from an older design or doc:
- the brief and the research
- every partner and mentor meeting
- the decisions we reversed
- how the design and the model evolved

If the two files disagree, this one wins.

## 1. What we're building

- **Baymo** is an iOS app for parents of children aged 3–10 with a heart condition that needs regular ECG monitoring (any condition, not only congenital heart disease). The parent puts an ECG vest on the child at home and records a check of about 10 minutes. The app compares it with the child's hospital baseline ECG and tells the parent what to do next, without the parent reading the ECG.
- **Doctor dashboard**: a Mac app where the doctor sets up a patient, sends the profile to the parent's phone, and later reviews the checks, symptoms and journal.
- **Partners**
  - Dr. Mohammad Ikhsan ("Pak Ihsan"), RCBE FTUI (Universitas Indonesia): the vest and its data. He sets the project's scope.
  - Dr. Winda Aswani, paediatric cardiologist at RSAB Harapan Kita, Jakarta: clinical lead, with Dr. Wira and Dr. Eki.
  - We're building for RSAB only for now.
- **Team**: Apple Developer Academy @ BINUS Bali, final challenge. Six people; Ish is the PM. The Jira team is "Banana Bread". Hand-over is about 27–28 Nov 2026.
- **The app isn't a medical device and doesn't diagnose.** If a child seems very unwell, the parent goes to hospital, not to the app.

## 2. How to work in this repo (rules for Claude)

1. Read the code you're changing first. Keep each change small and focused, and don't rewrite teammates' code that already works.
2. After changing code, build in Xcode and fix every error and warning you caused. Run it in the simulator and check the screen against the Figma final design.
3. **Commit or push only when Ish asks.** Work on a branch, never force-push, never rewrite shared history.
4. **Never invent medical content.** Symptom advice, first aid, urgency and time frames come from the doctors only. Mark anything new or unconfirmed `[Needs doctor check]`. Mark vest or hardware assumptions `[Needs RCBE check]`.
5. Synthetic data only. The demo child is "Rakha Wijaya" (made up). No real patient data in code, tests, screenshots or commits.
6. RCBE's research paper is confidential to the team. Don't copy its content into the repo, comments or commits.
7. Don't change the designer's copy unless the change is obvious, and say which strings you changed and why.
8. Follow Apple's Human Interface Guidelines. The design is iOS 26 Liquid Glass (`.glassEffect`). It should feel Apple-native and calm, like a health app, with Baymo's own personality.
9. When you finish, say what changed and what to test.

## 3. Copy rules (parent app)

- Buttons are in Title Case ("Start ECG Check", "Back to Today"). Everything else is in sentence case.
- A recording session is a **"check"**.
- **Never say "abnormal"** to parents. Use "different from usual", "a change was found" or "changes detected".
- **No he/she pronouns.** Use the child's name ("It helps Rakha's doctor").
- Short sentences, plain words, one main action per screen. Calm and kind, never "don't stress".
- The main card says "Start ECG Check", not "Record ECG".
- "Contact your doctor" means the child's real doctor outside the app. There's no in-app chat and no AI doctor.

## 4. Clinical rules confirmed by the doctors

From the meetings on 26 Oct and 14 Nov 2026. Full notes are in the links (section 11).

**Symptom levels** (the doctors agreed with these "for this time")

| Symptom | Level | Notes |
|---|---|---|
| Fainting | Go to hospital now | Emergency |
| Seizure | Go to hospital now | Emergency |
| Dizzy or nearly fainting | Check with your doctor | Dr. Wira, 14 Nov. The current design groups it with Fainting; this needs a decision |
| Chest pain | Check with your doctor | Most chest pain in children isn't from the heart (Dr. Wira) |
| Heart pounding, short of breath, sudden weakness | Check with your doctor | |
| Tired quickly, something else | Symptoms logged | |

**Time frames**
- Emergency: go to the nearest emergency room as soon as possible. Indonesia's emergency number in the design is **119**.
- "Check with your doctor": within 24 hours, 48 at most. The final design says "today", which needs a decision.
- A detected ECG change: if it persists (for example the heart rate drops from 100 to 50–60), go to the emergency room. If it's brief (a short dip while asleep), not straight away.
- Families see a GP at primary care first, who refers them to the paediatrician. There's no family doctor system.

**Schedule**
- New patients: one check of about 10 minutes **once a day** until the one-week outpatient review. Then the doctor lowers it in phases once the child improves.
- The final design and demo data show two a day, which needs a decision. The doctor sets the schedule; parents set reminder times.
- Check length can be set per child.
- Reminders: any time during the day, ideally at about the same time each day. A check can't be "missed" by the clock.
- If the signal is lost mid-check, the check restarts from 0:00. It can't resume.

**Contact**
- Never a doctor's personal number. Use RSAB Harapan Kita's hospital/referral number (the Ministry of Health's SPGDT referral system).
- The exact number is still to be confirmed.

**First aid (Get Help)**
- Not approved yet. Planned structure: basic life support first, then different steps for a slow rhythm (bradyarrhythmia, go to the ER now) and a fast one (tachyarrhythmia, rest, recheck, repeat the ECG).
- The doctors base it on the Japanese paediatric arrhythmia guidelines and the Royal Children's Hospital Melbourne guidelines.
- Until they send approved steps, Get Help shows only Call 119, the child's doctor and hospital, and Log symptoms.

## 5. Parent app: screens in the final design

Figma: file `WOlrrPfQ0iQVWfxDpidCqv` ("CH7 – Final Design"), page **"✅ Final design (DO NOT CHANGE)"** (node 5434:65399). Treat it as read-only. The design system is on the "🚦 Design System" page.

- **Onboarding**
  - Welcome → This app doesn't replace medical advice → What we record (with the Privacy Policy sheet) → Enter Doctor Code (6 digits).
  - Profile connected (name, date of birth, heart condition) → Connect your vest (Bluetooth permission). If needed: Allow Bluetooth for Baymo, or the "Bluetooth is turned off" sheet.
  - Searching for your vest → Vest Found sheet (Connect / Not My Vest) → Vest connected → Turn on notifications → Set reminder times → Home.
- **Home (Today)**
  - Date header and profile button.
  - Optional cards: "Has Rakha seen a doctor?" after a change, and the "Tonight: How was Rakha's day?" journal prompt.
  - The big check card: "Start ECG Check", which changes to "Done for today".
  - Symptoms tile (bottom left) and Journal tile (bottom right).
  - Tab bar: a glass capsule with Today and History, plus a separate round red Get Help button.
- **Check**
  - **Get Ready:** vest status, the electrode diagram ("5 of 5 in place"), and the electrode-off and vest-not-connected states.
  - **Recording:** 10:00 countdown, rising wave, "Rakha is moving" warning, Stop.
  - **If the check stops:** Vest Disconnected or Signal Lost, both restarting from 0:00.
  - **Comparing**, then the **Result**: All looks good / Changes detected / Unable to determine.
  - **Full Recording:** 4-second strips with "Different here" marked.
- **Log symptoms**
  - 8 tiles, a "something else" text field, notes, and "Started" date and time.
  - Three outcomes: Symptoms logged / Check with your doctor (Record a Check Now) / Go to the hospital now (Call 119).
- **Journal**
  - Activity Journal with Say It Instead (speech to text).
  - Add Activity: a list of daytime and nighttime presets, a per-activity log sheet with a note and time, and "Add new activity".
- **History**
  - Week strip with day markers, then the day's timeline (checks, symptoms, journal).
  - Calendar sheet with a legend: all done / some done / change found / missed.
  - Check detail.
- **Profile**
  - Locked: About Rakha (condition, doctor, hospital) and ECG Schedule.
  - Reminder times.
  - Help: how to put on the vest, Privacy Policy.
  - Delete All Data, which needs the device passcode.
  - Doctor Sync code sheet.

## 6. Doctor dashboard (Mac)

- **Figma:** the "Doctor dashboard (Mac)" page (5395:5759, starting with "1 · Patient overview") and the "🖥️ Doctor dashboard" page.
- **Core jobs:**
  - Add a new patient and send the profile to the parent's phone with a code.
  - Review patients.
  - See each check, the symptoms and the journal in a clean, doctor-focused layout. Follow the HIG, without the parent app's personality.
- **Requested by the doctors on 14 Nov:**
  - Add medical record number, sex, parent's phone number, diagnosis, medication and underlying disease.
  - Add an **all-leads page** (5 leads, less detailed) beside the detailed single-lead view.
  - Show the **baseline ECG next to each check**.
  - **One verifying doctor** confirms conclusions: "Mark as Reviewed" becomes read plus verified.
  - Change the New Patient schedule to once a day, with phases.
- **Data:**
  - The phone and the Mac exchange data with a code, over Bluetooth or local network. There's no central server, because the data is sensitive.
  - The doctors still want the parent's phone number stored.
  - Baselines come from hospital ECG machines as PDF, or CSV/Excel from RCBE.
- **Next session the doctors asked for:** analysing a baseline from PDF (PR interval, QTc) and showing it in the dashboard.

## 7. Hardware, signal and model

- **Vest:** RCBE FTUI, 5 electrodes (right arm, left arm, chest, right leg, left leg), ESP32, Bluetooth LE. The app sends the start signal.
- **No BLE protocol or children's data from RCBE yet.** Simulate the vest until they deliver.
- **Samples from RCBE (a healthy adult, "Patient5", 10 Jun 2026):**
  - A GE MAC 5 resting 12-lead XML: 10 s at 1000 Hz, with HR, PR, QRS and QT.
  - A vest CSV with raw Lead I, Lead II and V1, about 9,600 rows, with no sample rate or units in the file.
- **Results the model must give:**
  - No change.
  - Change detected, with where it happened in the check.
  - **Unable to determine** (mandatory): try again, or call the doctor if it keeps happening.

## 8. Design tokens (from the final Figma)

- **Colours:**

  | Use | Hex |
  |---|---|
  | Accent / buttons | `#009CA6` |
  | Title teal | `#00929C` |
  | Body text | `#4F5B5D` |
  | Ink | `#1A1A1A` |
  | Mint | `#E3F8FA` |
  | Wave | `#B0ECF0` |
  | Fade | `#E6F9FA` |
  | Check card | gradient `#F7FCFC` → `#D3EEF0` |
  | Tiles | `#F3FBFB` |
  | Yellow card / bar | `#FFFBEB` / `#FFDA46` |
  | Red card / bar | `#FFF0F0` / `#D70015` |
  | Yellow button | `#FCCC09` |
  | Red button | `#E85B52` |
  | Electrode OK / off | `#248A3D` / `#E00012` |

- **Type:** SF Pro. Titles Bold 28. Body 17. Buttons Medium 17, white, on 52 pt glass capsules tinted teal.
- **SF Symbols:**

  | Use | Symbol |
  |---|---|
  | Fainting | `hurricane` |
  | Heart pounding | `bolt.heart` |
  | Sudden weakness | `figure.fall` |
  | Seizure | `brain.head.profile` |
  | Tired quickly | `battery.25percent` |
  | Chest pain | `bandage` |
  | Short of breath | `lungs` |
  | Something else | `ellipsis.circle` |
  | Symptoms tile | `waveform.path.ecg.magnifyingglass` |
  | Journal tile | `square.and.pencil` |
  | Today tab | `heart.fill` |
  | History tab | `book.fill` |
  | Get Help | `cross.case.fill`, red |

- **Illustrations:** most SVGs use filters, masks or blend modes that Xcode's SVG renderer can't draw, so export them as PNG @2x/@3x. Known export issues:
  - The bottom half of `Phone2.svg` is white.
  - `Unable to determine.svg` has non-breaking spaces in its filename.
  - `Notification.svg` says "5 minutes", but checks are 10.

## 9. Reference prototype (not the production app)

Claude built a full SwiftUI prototype of the final design to test the flows. It's on Ish's Mac at `~/Downloads/Temppp/Baymo`.

- It builds cleanly on iOS 26–27.
- Demo doctor code: 482913.
- Profile → Demo controls switches between 1-minute checks, results and problem states.

Pieces worth reusing in the real app:
- `Theme/` (palette and glass button components).
- `VestDiagramView`: the electrode positions in the 284×162 Figma space.
- Exact copy strings for every screen.
- `ECGSynth` and `ECGAnalyzer`: synthetic ECG and a simple beat detector for testing without the vest. **Not clinical.**
- `SampleData`: synthetic history.

It is a reference only. The dev team's code is the real app.

## 10. Open questions and decisions pending

1. Two checks a day (design) or one (doctors)? And how should the phases show in Profile?
2. "Today" or "within 24 hours" on Changes detected and Check with your doctor?
3. Split "dizzy or nearly fainting" from Fainting? That means a ninth tile or a copy change.
4. Lead with "go to the emergency room" as well as Call 119?
5. Which RSAB referral number to show, and is it public?
6. The approved first-aid steps, and does the profile need the child's arrhythmia type (slow or fast), set by the doctor?
7. Can the model say whether a change persists? That decides "see a doctor within 24 hours" or "go to the ER now".
8. Age range: 3–10, or up to 12?
9. Who is the verifying doctor, and what can each RSAB ECG machine export?
10. Data protection (UU PDP; GR 33/2026 compliance by 16 Jan 2027): where do the MRN and parent's phone number live?
11. Language: the PRD made Bahasa Indonesia content a must-have, with the app following the iPhone's language. The final design is English only. Who translates and checks the medical wording in Bahasa?
12. Offline: the PRD wants recording and results to work without internet (should-have). Check the team's code doesn't need a connection for a check.

## 11. Docs and links

These are Claude docs. Teammates can open them only if Ish shares them.

- Main PRD and Feature PRDs (two tabs): https://claude.ai/code/artifact/472bd75e-b262-40b2-8744-9e4ab5c925c8
- Dr. Winda meeting notes, 14 Nov 2026 (full transcript): https://claude.ai/artifact/TjZToD2ByYY5gUEQJ5NJb8
- Dr. Winda meeting summary, 26 Oct: https://claude.ai/artifact/V5YFgf1DrSpoXQXpTExveF
- Meeting plan and questions (13 Nov): https://claude.ai/artifact/7QMG2UMkCv4Ktuu8jpa26G
- Symptom warnings draft for Dr. Winda: https://claude.ai/artifact/8XWkRdHqfrRd8ZETYrBhRf
- Baymo Doctor Dashboard (HTML hi-fi): https://claude.ai/artifact/5cMUWzP472VSgxsmcCRV4a
- Figma: https://www.figma.com/design/WOlrrPfQ0iQVWfxDpidCqv/CH7---Final-Design?node-id=5434-65399
- Jira ticket format (from the PM mentor): title, user story, Given/When/Then acceptance criteria, positive and negative cases, supporting docs, subtasks, definition of done.
