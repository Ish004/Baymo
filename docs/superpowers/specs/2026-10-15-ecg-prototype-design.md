# Home Heart Monitoring App — Prototype Design

Date: 2026-10-15, updated 2026-10-16 for the team's reworked flowchart ("[AM] C26 – Sunrise", variant A)
Source: PRD "Home Heart Monitoring App (Pediatric ECG)", Apple Developer Academy final challenge

## 1. Purpose

A clickable iOS prototype of the team's flow, variant A: everything runs on the parent's phone, and the doctor uses the same app behind the clinic PIN.

- **ECG vest:** simulated. The facilitator's scenario decides what the live check and recording show.
- **Apple Watch:** real. The app reads the ECG recorded on the watch from Health, checks it and compares it with the baseline using prototype rules. A "Simulated" mode keeps the flow working on the iOS Simulator.
- **Reminders:** real local notifications with Snooze and Start actions.
- **Storage:** none. Relaunching starts again.

Variant B (the doctor's own iPhone with QR codes) is out of scope.

### Success criteria

- A first launch runs the whole clinic set-up and ends on Home.
- Every branch of the everyday flow can be shown on demand: guided and short Get ready, vest not found, no heartbeat, loose electrode, child moving, signal lost, no change, contact your doctor, serious sign ticked.
- A reminder arrives at the scheduled time; Snooze reminds again in 15 minutes; Start opens the recording.
- Parents never see the model's reasons or a waveform. Doctor access (PIN `1234`) shows both, and locks after 5 wrong tries.
- No clinical wording is presented as approved; drafts carry a "Draft — not approved by RSAB" badge.

## 2. Decisions

| Topic | Decision |
|---|---|
| Stack | SwiftUI, Observation, HealthKit (read-only), UserNotifications. No third-party dependencies. Liquid Glass controls. |
| State | One `@Observable` `DemoStore`, owned by the app delegate, in memory. |
| Language | English; Bahasa Indonesia shown as "coming soon". Strings go through a String Catalog. |
| Devices | The vest and Apple Watch are both parent choices. The flowchart's vest flow applies to both where it can. |
| Notes | Optional, on the result screen, with two safety prompts kept (decided with the team). |
| Electrodes | Numbered 1–5 on a body diagram, with the body location in the text. Numbering is a placeholder until RCBE confirms it. |
| Position | "Position" in the schedule is the child's body position during recording: lying on the back, half-sitting, sitting. |

## 3. Flow

```
First launch ─▶ 0. First clinic visit ─▶ 1. Home
                                         ├─ Start / reminder ─▶ 3. Get ready ─▶ live check ─▶ 4. Record ─▶ 5. Result ─▶ Home
                                         ├─ 6. Emergency help (from every screen)
                                         └─ 7. Profile ─▶ History calendar · 8. Doctor access · Language · Terms
```

### 0. First clinic visit (`SetupFlowView`)
1. **Welcome:** choose language. A long-press on "Welcome" opens the facilitator panel.
2. **"Please hand the phone to the doctor"**, then the clinic PIN.
3. **Child's profile:** name, date of birth, heart condition, care team and phone.
4. **Baseline ECG:** vest (simulated, 5 s) or Apple Watch (real or simulated).
5. **Schedule:** times each day, length (5/10/15 min), position.
6. **"Please hand the phone to the nurse":** pair the vest (simulated), then a **practice recording** with the parent. It runs the normal flow; nothing is saved and there's no result.
7. **Plan:** the child's plan and where Emergency help is.
8. **Turn on reminders:** asks for notification permission and schedules daily reminders. Then Home.

### 1. Home
- **Next recording card:**
  - **Due** (30 minutes before a scheduled time until an hour after, nothing recorded yet): "It's time to record", Start, Snooze 15 minutes.
  - **Snoozed:** until when, Start.
  - **Otherwise:** next time, Record now.
- Last recording ("No change" / "Doctor to check").
- Emergency help.
- Profile button in the top bar.

### 2. Reminders (`ReminderScheduler`, `AppDelegate`)
- A repeating notification at each scheduled time: "Time for Rakha's heart recording".
- **Snooze 15 minutes** (in the notification) reminds again without opening the app.
- **Start now** or a tap opens the app straight into Get ready.
- Changing the schedule in doctor access reschedules the reminders.
- **Known issue, parked on 2026-10-16:** a reminder arrives on the Simulator, but tapping the banner crashes the app. Not investigated yet; there's no UI test for reminders until it's fixed.

### 3. Get ready (`GetReadyView`)
- **Device choice:** vest or Apple Watch, remembered.
- **First 3 recordings with a device:** "We'll guide you step by step", then the full guide one step per page (position and calm, top off, vest on and fastened, press electrodes 1–5, switch on; or Apple's Watch steps).
- **From the 4th:** a short checklist (position, calm, vest on, switched on, or the Watch equivalents) with **Show me how**.

### Live check (`VestCheckView`)
- Rows: **Vest connected · Heartbeat signal · All 5 electrodes touching the skin**.
- A body diagram with numbered electrodes turning green one by one.
- **Faults:**
  - **Vest not found:** "Switch the vest on and keep the phone close by."
  - **No heartbeat:** "Help Rakha stay still and calm for a moment."
  - **Electrode 2 off:** "Electrode 2, on the upper left side of the chest, isn't touching the skin. Press electrode 2 gently…"
- The parent taps **I've fixed it**. In the real app the check updates by itself.
- **All green:** Start recording.
- **Apple Watch** keeps its own check: recording found · heartbeat found · clear enough to read.

### 4. Record (`RecordView`)
- Countdown ring with a calm "breathe" circle, no ECG lines.
- **Child moving:** a gentle "Movement detected" banner, and the recording continues.
- **Signal lost:** a "Signal lost" screen, then back to the live check, which runs again, and the recording restarts from zero.

### 5. Result (`ResultView`)
- Saved as soon as it's shown, with doctor-only reasons.
- **No change:** "similar to the hospital recording from 3 Oct", next recording time. **Please contact your doctor:** one-tap call and draft tips.
- **"Noticed anything? (optional)":** ten observable signs plus "I'm worried", and a note. Ticks save straight into the recording.
  - **A serious sign** (blue lips, fainting, chest pain, racing heart) shows the "call 119 / Emergency help" card in the bottom bar.
  - **Any sign on a No change result** adds "please tell your care team" with a call button.
- Done returns Home.

### 6. Emergency help (`EmergencyView`)
- First aid for the child's condition as a step-by-step pager, with picture placeholders and draft wording.
- Call an ambulance (119), call the care team, and "Can't get through? Call 112", always on screen.

### 7. Profile (`ProfileView`)
- Child's details and care plan.
- **History:** month calendar, each day marked with its result; tap a day for its recordings, then the detail.
- Doctor access, Language, Terms and privacy (placeholder).

### 8. Doctor access (`DoctorAccessView`)
- **Clinic PIN.** After 5 wrong tries it locks for 1 minute.
- **Doctor screen:** the child's summary, update the baseline, update the schedule, child's details, change PIN, and the history calendar with all three statuses and the model's reasons.
- **Exit doctor mode:** "Please hand the phone back to the parent", then Home.

### Facilitator panel (prototype only)
Long-press the title on Home or Welcome.
- **Start:** from the first clinic visit, or Home with the demo child (3 recordings, so the short Get ready shows).
- **Scenario for the next attempt:** normal, no signal, child moving (no heartbeat), loose electrode (choose which), child moving during recording, signal lost during recording, abnormal, unsure.
- **Apple Watch data:** Real / Simulated.
- **Home and reminders:** recording due now, send a reminder in 10 s, reset the first-3 guide counter.
- Vest recording length, doctor PIN.

## 4. Apple Watch logic

- **Steps** follow Apple's ECG instructions.
- **Fetch:** a live anchored HealthKit query for an ECG that started after the flow opened; 90-second timeout.
- **Checks:**
  - **Beat detector:** slope energy, moving-window integration, adaptive threshold. Needs at least 10 beats at 40–250 bpm with a consistent shape.
  - **Clarity:** Apple didn't classify it as Poor Recording, and it is at least 25 s long.
- **Rules:**

  | Watch data | Status |
  |---|---|
  | Atrial fibrillation | abnormal |
  | Inconclusive | unsure |
  | Heart rate ≥ 20% from baseline | abnormal |
  | Heart rate 15–20% from baseline | unsure |
  | Otherwise | no change |

- **Limits:**
  - Apple's ECG app isn't intended for people under 22.
  - ECG v1 reports "inconclusive" at 100–120 bpm.
  - Testing with adults needs a Watch baseline first.

## 5. Medical content and research

Symptom list, tiers and prompts are researched drafts (CHAT2 parent tool, NHS, Oxford University Hospitals, GOSH, Boston Children's). Sources and open questions are in `CareContent.swift`. 119 is Indonesia's national medical emergency line; Jakarta's ambulance service also answers 112.

### Open questions
- **For RSAB:**
  1. Are a racing heart, fainting and chest pain "ambulance" or "call the team"?
  2. Keep both safety prompts?
  3. RSAB's emergency department number.
  4. First-aid steps and tips for each condition.
- **For RCBE:**
  5. Electrode numbering and vest steps.
- **For the team:**
  6. The collapsed sticky notes in the flowchart PDF.

## 6. Verification

- **Unit tests (Swift Testing):**
  - beat detector, Watch checks and rules, simulated Watch scenarios
  - "recording due" window, symptom ordering
  - PIN lockout, first-3 guide counter, history calendar grid and worst status
  - reminder trigger times and reminder actions
- **UI tests:** the first clinic visit end to end, the everyday vest recording, Show me how, Apple Watch with a serious sign, loose electrode, child moving, signal lost, contact your doctor, emergency pager, Profile and history, doctor access with hand-back, PIN lockout, the facilitator panel. Each saves screenshots for review.

## 7. Out of scope

Variant B, real vest or BLE input, the ML model, persistence and sync, voice guidance, Bahasa Indonesia strings, clinical wording.
