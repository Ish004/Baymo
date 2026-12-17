# Baymo: full project history

This is the long version of the project, from the brief in September to the hand-over in November 2026. It covers what we researched, what the partners and mentors told us, what we decided and what we changed our minds about.

**How to use it**
- **CLAUDE.md holds the current rules.** Where this file and CLAUDE.md disagree, CLAUDE.md and the latest date win. Older decisions are kept here so nobody rebuilds something we already dropped.
- Dates are 2026. "Pak Ikhsan" is Dr. Mohammad Ikhsan (RCBE FTUI). Codes like BB-127 are Jira tickets; codes like RES-1 are feature IDs from the Feature PRDs.
- Medical content in this file is what the doctors and researchers said, not advice. Anything shown to parents still needs doctor approval.

---

## 1. Timeline at a glance

| When | What happened |
|---|---|
| Fri 25 Sep | Design brief created by Brandon. The hospital offered three challenges; the team took the pediatric home ECG one |
| Late Sep | Talk with Joe (Head of Academy): scope, data ethics, first week on research |
| Week 1 (to ~2 Oct) | Desk research on CHD, pediatric ECG devices, home monitoring programmes and papers |
| ~5 Oct | Discussions with Richard, and with Brandon and Richard, to prepare questions |
| 5 Oct | Kick-off call with Pak Ikhsan (RCBE): the vest, data, scope, safe defaults |
| ~6–8 Oct | Team ML discussion on baselines; Richard check-in on offline use, movement and ResearchKit |
| 8 Oct | First PRD written |
| 12–16 Oct | Forum research, human-centred AI and privacy law research, tech feasibility report, lo-fi sketches (Miro) |
| 19 Oct | Feature PRDs: 20 features ranked |
| 20 Oct | Apple mentor session ("decide who your app is"). RCBE paper and the data format basics received |
| 21 Oct | Design mentor session. Apple Watch, grandparents persona and CHD-only scope dropped |
| 22 Oct | Senior Apple mentor (Gilbert) session. Children's vest won't exist in time, so a simulator; no ethical clearance to talk to CHD families |
| 23 Oct | Lost signal means restart from 0:00. User flow v2 (parent only). Mac app for doctors first considered |
| 26 Oct | **First meeting with Dr. Winda** (and Dr. Eki) |
| 27 Oct | Team decisions after the meeting: record any time, journal, parents set reminders |
| 29 Oct | Full mentor session: Today shows one thing, three inputs, History is mainly for the doctor |
| 29 Oct–2 Nov | Prototype v4 ("Olaf") |
| 30 Oct | Symptom warnings drafted for Dr. Winda |
| 9–10 Nov | Move to real Figma (Education plan). Polish audit, then the v2 polish of all 33 frames. Checks have no set time |
| 11 Nov | App renamed **Baymo** (was Olaaf/Olaf) |
| 13 Nov | RCBE answers and sample files. Doctor dashboard concept. Plan for the second doctor meeting |
| 14 Nov | **Second meeting with Dr. Winda, Dr. Eki and Dr. Wira** (details in CLAUDE.md section 4) |
| 19 Nov | Claude's SwiftUI reference prototype of the final design built and tested |
| 20 Nov | Feature freeze in the sprint plan. The dev team's code moves into Claude Code with this handoff |
| 23–28 Nov | Buffer week: testing, fixes, hand-over (~27–28 Nov) |

---

## 2. Where it started (September)

### The brief (25 Sep)
- **Background:** Pak Ikhsan's team at RCBE FTUI and RSAB Harapan Kita want a user-friendly home ECG for children with heart disease (congenital, acquired and others) who are prescribed regular ECGs, sometimes several a day. Parents also need first-aid guidance, because without an ECG, visible symptoms often show up too late.
- **Split of work:** RCBE builds a 5-lead vest; the Academy builds the companion app that receives, analyses and reports, and guides parents in an emergency.
- **Users:** parents of children aged 3–10 first, then later newborns to age 3.
- **Design challenge:** "How might we design an experience that helps parents feel confident monitoring their child's heart health at home?" The app shouldn't intimidate the child.
- **Expected outcomes:** more parents confidently monitoring and handling emergencies, and fewer emergencies turning into crises because of late treatment.
- **Deliverables:** a working app that reads and analyses an ECG, detects changes and guides emergencies. It should also give doctors a recap, and include an emergency first-aid guide.
- **Project type:** "Making a Movie", meaning design the experience that bridges the hardware and the software, not only the screens.

**Project anchors**

| Anchor | What it means here |
|---|---|
| Constrained | The 8-week schedule |
| Optimised | Scope |
| Compromised and accepted | Budget, so the AI is simple and the first version is basic |

**Targets in the brief:** AI recommendations at least 95% accurate (must have), anomaly classification at 90% (good to have), and a device that's about 95% similar to a 12-lead ECG.

**Risks listed:**
- leaked data
- misreads
- connection failures
- the app reading data wrongly
- wrong advice

**People**
- Team: John, Ish (PM), Danil, Ana, Baeni and Talin.
- Core stakeholders: Pak Ikhsan, Richard (challenge mentor) and Brandon (student affairs).
- Consulted: Mila and Handy (tech mentors), Pru (design mentor) and Joe (Head of Academy).

### Choosing the challenge
The hospital side offered three challenges:
1. **Pediatric home ECG** (this one).
2. **An epilepsy questionnaire with AI.** It reported about 96% accuracy, and the aim was to roll it out across Indonesia's islands; it was for doctors.
3. **Drug-resistant epilepsy.** It had about 250 subjects and about 60% model accuracy; the brief was to improve the model.

Other points from that meeting:
- The team owns the design and tech IP; the data and research stay with the partners.
- The work is unpaid and remote over Zoom from Bali.
- Everyone on the partner side speaks English, but the end users speak Bahasa.

### Talk with Joe, Head of Academy (late Sep)
- **The core scenario:** "I'm a parent of a young child with a heart condition and I want to take ECGs at home. How can technology make that better?"
- **The team's scope:** UI, UX and code, not hardware.
- **Experience problems to solve:**
  - placing sensors on a growing body (camera overlays or visual guides)
  - crying and movement ruining the signal, so show which sensor is losing signal
  - turning readings into decisions, for example when to "pack your bags and travel to Jakarta"
- **An ethical line:** never touch un-anonymised clinical data. Use anonymised datasets or synthetic data only. IMERI holds national health data.
- **Timeline:** it runs to late November so there's time for at least one deep round of user testing.
- **Working setup:** one point person, a WhatsApp group with the partners, and Jira.

---

## 3. Week 1 desk research

### Heart disease and ECG basics
- **CHD** is a structural problem present from birth. It's many conditions, from mild to needing early surgery.
  - It affects about 8 in 1,000 births, and about a quarter of cases are "critical".
  - A 2020 Yogyakarta study found about 80% of critical cases reached specialist care late, and 60% of critical cases died because of late diagnosis.
- **An ECG shows the heart's electrical activity** (rate and rhythm), not the structural defect itself.
- **Children's heart rates differ by age.** Babies of 1–6 months average 125–145 beats a minute, and the adult resting rate isn't reached until the late teens. Adult thresholds can't be used.
- **Why home ECG monitoring starts:**
  - after heart surgery, when rhythm problems are common
  - the high-risk "interstage" period between surgeries for single-ventricle hearts
  - symptoms such as palpitations, fainting or chest pain on exercise
  - known rhythm conditions such as SVT, long QT or heart block
  - family history
  - medication changes
  - pacemaker checks
- **Findings are usually sorted into levels:**

  | Level | Example | What happens |
  |---|---|---|
  | Minor | Occasional extra beats | Logged and reviewed at the next visit |
  | Moderate | An SVT episode | Contact the care team |
  | Severe | VT, complete heart block | Emergency services, and CPR if the child collapses |

  The app must never be the only line of defence for severe events.

### Existing devices

| Device | What we learned |
|---|---|
| KardiaMobile (1- and 6-lead) | With babies and toddlers, recording often took two people. In an NHS study, 18% of home recordings failed because the device was held the wrong way round. The 6-lead isn't accurate enough in children for detailed measures |
| Kardia 12L | Five electrode placements give a 12-lead ECG through one cable. A good model for "what to simplify" |
| Apple Watch ECG | Single lead. Not intended for people under 22 |
| Zio patch | One sticker worn up to 14 days. 69% of children preferred it to a wired Holter, because there are no wires and they can shower |
| Owlet sock / BabySat | Pulse and oxygen, not ECG. On the prescription version, the child's doctor sets the alarm limits. This raised who sets alert thresholds |
| Movesense MD | Medical-grade sensor that exports PDF, CSV and EDF+ |

### Home monitoring programmes and papers
- **CHAMP** (US, high-risk babies): parents log weight, heart rate, oxygen and a 15-second video each day.
  - Deaths between the first two surgeries fell from about 17% to about 3%.
  - Parents used it as recommended about 61% of the time.
- **A German app programme's** main problem was language: 27% of its parents weren't native speakers.
- **CHAT** (UK), a traffic-light tool for parents:
  - green: carry on
  - amber: call the ward
  - red: call an ambulance

  It supported parents' decisions and their talks with staff.
- **AR smartwatch ECG placement study** (EHJ Digital Health 2023):
  - An iPad camera marked the chest positions, and the marker turned green when the watch was placed correctly.
  - All 50 participants could finish with help, but only 24% could finish without help.
  - Common problems were stopping early, pressing the crown and losing skin contact.
  - Lessons we took: guide the physical steps one at a time, give instant feedback (visual, sound and haptic), and add a short tutorial first.
- **Toba et al. 2025** (deep learning on school-age 12-lead ECGs):
  - The model reached an AUC of 0.87.
  - Three pediatric cardiologists first disagreed on 29% of the test ECGs, so reading children's ECGs is hard even for experts.
  - It was a proof of concept from one hospital on old data, and it labels "abnormal vs normal", not a diagnosis.
- **What doctors need with an ECG:**
  - age, sex, diagnosis, medication and previous procedures
  - why it was taken and the device used
  - lead set-up and placement
  - date, time and duration
  - body position, crying or moving, and signal quality

  For each item, decide whether it's captured automatically, asked once, inferred, imported or confirmed by the parent.
- **Early flow idea:**
  1. The parent measures.
  2. The app checks quality.
  3. The ECG is processed and interpreted.
  4. The app shows an approved result and action.
  5. The care team gets the data, and follow-up happens.

  When the signal is poor: check the sensors, hold the child still, wait until they're calm, reposition with the visual guide, and retry.

---

## 4. Partner meetings

### Kick-off with Pak Ikhsan, RCBE (5 Oct)
- **Connectivity:** build the app around general Bluetooth so it can connect to RCBE's vest and to other ECG devices. The vest will have new versions anyway. "As long as it's an ECG signal."
- **The AI:** classification (is there an arrhythmia or not) comes first. "Captioning", which describes what's in the signal, is what doctors ultimately want, but it was agreed as good to have.
- **The vest:**
  - RCBE's research focused on dry electrodes, because gel is messy at home, and on analog filters.
  - A dedicated ADC chip feeds a microcontroller, which sends over Bluetooth and also saves to an SD card as backup and for checking drop-outs.
  - Data is tiny: rows of numbers as tabular JSON, not images. The ECG picture is rebuilt on screen.
  - Analog filtering happens on the vest; digital filtering is up to the app.
  - Sampling is about 250 Hz "if I'm not mistaken", set well above what's needed for redundancy.
  - Five leads were chosen with the national heart centre's doctors, to see different sides of the heart.
- **How it's used:** like an athlete's vest. The parent puts it on, adjusts the straps, and the app says when the electrodes are right. Recordings last from 3 to about 15 minutes, as the doctor needs. The state varies (resting, sleeping, after a walk), and it's generally once or twice a day, not worn all day.
- **Who it's for:**
  - any CHD condition, with the limit set by age instead
  - under 3s usually stay in hospital
  - children of 3–10 (or up to 15) are sent home "strong enough to go home, but fragile enough that if they're not monitored they could come to the hospital late"
  - children are already diagnosed: it's monitoring, not diagnosis
- **Baselines:** each child's hospital ECG is the baseline. Many are printed, so they're photographed or scanned. Each child is compared with their own baseline, not with a healthy child.
- **Data:**
  - a large public children's dataset from China (the ZZU pediatric ECG dataset)
  - rare conditions have very little data, so focus on well-represented ones
  - health records likely can't be shared, so RCBE students used synthetic records
- **Results and safety:** alert without causing panic and give clear next steps. Anything the app tells a parent to do must be validated by doctors. **The safe default is go to hospital / contact the doctor**, and an unsure AI always recommends contacting the doctor.
- **Doctor dashboard:** a later phase. The parent app and the vest come first.
- **Talking to patients:** needs ethical clearance (an ERB). Pak Ikhsan would check with Dr. Winda; in the end it wasn't possible (22 Oct).
- **Testing without the vest:** an Apple Watch or simulated signals are fine for testing the flow. Simulated signals are "too perfect" for testing the AI.

### First Dr. Winda meeting (26 Oct)
Present: Dr. Winda and Dr. Eki (RSAB), and Pak Ikhsan. It was in English and Bahasa. Full notes are in the "Dr. Winda meeting summary (26 Oct)" doc.
- **Who home ECGs are for:** children with arrhythmia, and children with CHD only when they're at risk of one (for example left atrial isomerism, a pacemaker or a slow heart rate). "Not all CHD."
  - About 50% of their child heart patients have CHD and about 15–20% have arrhythmia.
  - Every diagnosed arrhythmia is monitored; only the frequency differs.
- **Two kinds of arrhythmia:**
  - fast (for example SVT): "the heart keeps pounding", often set off by fever or tiredness
  - slow: nearly fainting or fainting
- **Age groups doctors use:** babies under 1, small children 1–3, and big children over about 3. Our 3–10 range is mostly big children, who can say what they feel.
- **How doctors talk to parents:**
  - Plain words: *listrik jantung*, "the heart's electricity": "Your child's heart electricity is going fast in the upper chambers."
  - Always compared with the last ECG ("it's improved since the first one").
  - Parents are **always** told about a change, whatever their background, and sign an education form.
  - Life-threatening findings, such as ST changes, are spelled out.
- **What doctors ask:**
  - babies: feeding, floppiness, sleep, fever, crying, nappies, a visibly pounding chest
  - children over about 2: palpitations, sudden weakness, fainting or nearly fainting, seizures, tiring quickly, chest pain
- **Schedule:**
  - Home checks once or twice a day, at no fixed time, always at rest and never straight after sport. Food doesn't matter; activity does.
  - Daily home monitoring is "the ideal situation" for dangerous arrhythmias.
  - An ECG **during symptoms** is the most useful.
  - Clinic follow-ups after two weeks, then monthly.
- **Journal:** families of new arrhythmia patients already keep a notebook with wake-up, meals, school, sport, bedtime and when symptoms happen. Doctors review it at two weeks, and it "needs a good system".
- **Keeping still:** under 5 is hard, so videos, toys and the parent holding the child help. Over 5, talking works.
- **The doctor's side:**
  - Baselines are mostly on paper, which fades and tears within months, so soft copies are much better.
  - Doctors want heart rate, the PR, QRS and RR intervals, at least the six limb leads (I, II, III, aVR, aVL, aVF), each lead shown separately, and the history.
  - Reading on a phone is fine ("on the go").
  - The vest records I, II and V1, and the app can work out III, aVR, aVL and aVF from them (IN-3).
- **Not covered:** emergency first aid. That came in the second meeting.

### RCBE answers (13 Nov)
- RCBE has no children's ECG data yet, because the vest hasn't been tested on children.
- Two sample files from a healthy adult test subject, "Patient5" (10 Jun 2026):
  - a GE MAC 5 resting 12-lead XML: 10 s at 1000 Hz, with HR, PR, QRS and QT measurements and the machine's statements
  - a vest CSV with raw Lead I, Lead II and V1: about 9,600 rows, with no sample rate or units in the file

### Second meeting: Dr. Winda, Dr. Eki and Dr. Wira (14 Nov)
This set the current clinical rules: symptom levels, time frames, the once-a-day schedule, the hospital referral number, the first-aid structure and the dashboard requests. They're in CLAUDE.md section 4, and the full notes are in the "Dr. Winda meeting notes, 14 Nov 2026" doc.

---

## 5. What mentors told us

### Richard, and Brandon with Richard (early Oct)
- We'd likely never get the physical vest, because of shipping risk and cost, so build on RCBE's data and recordings.
- Richard first pushed the Apple Watch as an alternative. It was dropped on 21 Oct.
- The focus is arrhythmia within heart disease.
- Normal ECGs vary with age, so consider age groups.
- Public datasets let ML start now, without waiting for the vest.
- **Prefer high sensitivity:** "a false alarm is far preferable to missing a cardiac emergency."
- Pak Ikhsan is a PhD, not a medical doctor; his students build the hardware.
- The vest is 5 electrodes on an ESP32 over BLE, sized for adults first, with a children's version planned.

### Richard check-in (~7 Oct)
- The doctor's side is out of scope for now; just keep the data.
- Investigate offline use: what if there's no Wi-Fi? Classification could run offline.
- Start with the assumption the child isn't moving or crying. Later detect it, or ask the parent. Onboarding can teach "stay still and quiet", like a blood pressure check.
- Look at Apple's ResearchKit.
- The app could one day check vest placement visually.

### Team ML discussion (~8 Oct)
- "Normal" means the child's own hospital baseline, not a healthy person's.
- Start with tabular signal data. Read up on RNN/LSTM for sequences; CNNs on images could be combined later.
- The ECG graph is for doctors, not parents.
- Brandon asked for an 8-week timeline, and pointed to John's earlier app for a good step-by-step pattern.

### Apple mentor session (20 Oct)
- An app is a person with a point of view. Pick its character first, and let the character make feature decisions.
  - Example: "the table guy" is a scorekeeper who doesn't take edits.
- Every screen answers one critical question. "Make a decision on what I want to see first. Don't just lay out the data."
- Progress means many sessions, not one session's numbers.
- The basics must work; then assume accuracy is solved and design the vision.
- UX is the world around the phone: rituals at the start and the end, and what happens after.
- Use the user's own words, not technical ones.
- Every feature changes who the app is.

### Design mentor (21 Oct)
- Explore 3–4 really different visual directions across the main flow: very medical, cute with a character, in between, and something completely different. Test them with parents rather than assume.
- **Cute isn't untrustworthy in Indonesia.** Grab and banking apps use it. The team's earlier mascot was dropped on an untested assumption.
- 90–99% of results will be fine, so the everyday can feel light while serious content stays serious.
- **"No change" and "change detected" must look and sound clearly different.** Change detected is the most important screen. After 14–20 fine days, parents stop looking closely.
- After a change: say exactly what to do, with the right level of concern. Parents may be at work or running a family business. Follow up gently ("confirm you've been to the hospital"), with no alarms or nagging.
- Never "abnormal", and never just "don't stress".
- Consider widgets, friendly reminders and long-term use. The countdown can show the start and estimated end time.
- The mentor liked the past-7-days history idea.

### Senior Apple mentor, Gilbert (22 Oct)
- The app is "a very skilled nurse, not a doctor".
- Calm comes from facts: tell parents what's happening and what to do next, not smiley faces or heavy animation.
- "Clinical" doesn't have to mean blue and white. Start from what peace and hope look like.
- **Situations matter more than personas:**
  - a rushed morning check
  - an evening check with a tired child
  - 3 am worry, when the parent goes to hospital, not the app
  - a change detected while the parent is at work
  - day 200, when everything is routine
  - set-up at the clinic
- Results should inform, not decide: describe what was seen and where in the recording, with urgency levels, rather than a yes/no.
- He challenged "parents never see the ECG": patient education helps long-term patients. This became BB-127.
- Get Ready problems should come just in time, one at a time, not as a checklist.
- Parents want patterns over time to show the doctor.
- Testing with parents of children with any long-term condition is fine for wording, clarity and fear.
- RCBE is the responsible entity for the device. An Indonesian medical-law expert should review wording before any real release.
- Ask Dr. Winda to role-play how she'd tell a mum about each result, and write down her exact words.

### Mentor session (29 Oct)
- **Today shows only the one thing to do right now**, worked out from the time and the prescription: check due, nothing due, log the day, or all done.
- **Three inputs:** the ECG check, a symptom logged as it happens, and the day logged once in the evening.
- **History is mainly for the doctor.** For the parent it's a short summary since the last check-up.
- **Get Help needs a calm entry** so parents aren't scared away from it.
- **Design rules:**
  - Show only what's useful now.
  - Every element needs a reason; if it has none, hide it, move it or shrink it.
  - Show a change of state through shape, colour and layout before words, like a stop sign.
  - Make recommended actions filled buttons and merely possible ones plain links.
  - Stay quiet when all is well.

---

## 6. Research on families and context (12–16 Oct, Miro)

**Forum research with families**
- Home feels less safe than hospital at first, but becomes normal within about a week.
- Many families stop daily checks over time: confidence grows, they get busy, or it feels like a burden.
- Medical language loses parents, and what they find online is too technical or worst-case.
- Parents can't tell which symptoms are heart-related, so they over-worry about colds.
- Parents value being able to phone the ward any time. Anxiety peaks around check-ups.
- Mothers are the main carers. Grandparents and relatives help, and careers often come second.
- Families travel far:
  - Adam Malik in Medan is Sumatra's only children's heart surgery hospital.
  - Halfway houses near Harapan Kita house families.
  - Surgery costs around Rp100m, BPJS covers about 30%, and about 90% rely on JKN.

**Indonesia context**
- Most people use Android and mobile data.
- Many speak a regional language at home.
- Specialist care is concentrated in Jakarta: RSAB and RSJPD Harapan Kita, and RSCM.
- Kemenkes (Feb 2026) puts new CHD cases at about 50,000 a year, with only about 5,000 children treated.

**Healthcare design priorities**
- clarity, safety, accessibility, trust and error prevention
- large targets, short sentences, limited choices and one main action per screen
- a calm, supportive feel
- explain what data is collected, why, where it's kept, who sees it and how to delete it

**Human-centred AI**
- Priorities in order: safety, privacy, transparency, efficiency, accessibility, user agency and reliability.
- AI supports judgement rather than replacing it.
- Show an AI disclaimer and design for uncertainty.

**Tech feasibility report**
- An offline iOS prototype is feasible if RCBE supplies the Bluetooth protocol and sample captures early.
- The biggest risks are the missing device interface contract and no clinical definition of "deviation".
- An "unable to assess" result is mandatory.
- A per-electrode check is only possible if the vest reports contact.
- A QR code can carry a token, not a waveform.

**Privacy law**
- Under UU PDP, health data and children's data are "specific" personal data.
- GR 33/2026 (signed 16 Jul 2026, compliance by 16 Jan 2027) requires a DPIA, breach notice within 72 hours, 72 hours to handle access, correction and consent withdrawal requests, and rules on cross-border transfer.
- If home ECGs count as medical records, Permenkes 24/2022 adds requirements: a server or certified cloud, offsite backup and SATUSEHAT interoperability.

**Inspiration**
- Apple Design Award apps: Gentler Streak, Headspace, Bears Gratitude, Tide Guide and Harvee.
- MacroFactor as a reference for the doctor dashboard.

**Interviews**
- Parent interviews were planned with general parents and parents of children with hospital complications, because CHD families weren't reachable.
- The question guide covered:
  - the child's care
  - travel to check-ups
  - who parents contact first
  - what they know about ECGs
  - phone and language use
  - what they check at home
  - what they bring to the doctor
  - their last worrying moment

---

## 7. Decisions that changed

Read this before building anything from an old design or document.

| Topic | Earlier | Now | When and why |
|---|---|---|---|
| ECG source | Apple Watch as an alternative or complement | RCBE vest only, simulated until the protocol arrives | 21 Oct: not intended for under-22s, not accurate enough |
| Who it's for | Infants and young children with CHD | Ages 3–10 with any heart disease needing regular ECGs, mainly arrhythmia | 21 Oct; Dr. Winda 26 Oct. Age 3–10 kept on 14 Nov (she suggested up to 12) |
| Persona | Mother plus grandparents | Mother only (proto-persona Widya); the child is the secondary user | 21 Oct: grandparents were too many open questions |
| Vest during the challenge | Borrow or test the real vest | Children's vest won't exist in time, so a simulator for the demo | 22 Oct |
| Talking to real families | Patient interviews via the hospital | No ethical clearance, so general parents | 22 Oct |
| Lost signal | Pause and resume | Restart from 0:00 | 23 Oct |
| Recording length | 3–15 minutes | 3–10 at first, now set per child (the design shows 10:00) | 23 Oct; 14 Nov |
| When parents record | Scheduled checks only | Any time, including during symptoms | 27 Oct, after Dr. Winda |
| Check times | Fixed morning and evening checks that can be "missed" | No set time: the doctor sets how many a day, each done any time that day, never "missed" by the clock | 10 Nov |
| Checks a day | Once or twice (26 Oct) | Doctors now say once a day for about 10 minutes until the one-week review, then fewer in phases. The design still shows two | 14 Nov; open decision |
| Reminders | Fixed recording times | The doctor sets the schedule. Reminders are first set at the clinic and parents can change them (Q14). With two checks a day, a morning and an evening reminder; on 14 Nov the doctors asked for about the same time each day | 27 Oct, 29 Oct, 10 Nov, 14 Nov |
| Journal | Separate journal tab, then one journal | No tab: a Journal tile on Today, and History shows checks, symptoms and journal together | 27 Oct, 29 Oct, 10 Nov |
| Today | Greeting, last result, 7-day strip | Big ECG card always on top, Symptoms bottom left, Journal bottom right, tonight prompt in the evening, no last result | 29 Oct, 10 Nov |
| "Only needed if symptoms" under Record a Check Now | Shown | Dropped: parents may want to record anyway | 10 Nov |
| History | A calendar inside Profile, no waveform | A History tab with a week strip, calendar sheet and day timeline, plus check detail and Full Recording | 29 Oct onward |
| Parents seeing the ECG | Never (Dr. Winda's early worry: they can't read it and might take it elsewhere) | Labelled ECG on results: Full Recording in 4-second strips with "Different here" | 22 Oct challenge (BB-127); decided 29 Oct (Q11); no lines while recording |
| Unsure model | Treat as "abnormal" and go to hospital | Its own result, "Unable to determine": try again, or call the doctor if it keeps happening | 29 Oct (Q12) |
| Symptom list | Placeholder notes field | Doctors' list: 8 tiles in three levels | 22 Oct, 26 Oct, 30 Oct draft, confirmed 14 Nov |
| Chest pain | An open question for the doctors | "Check with your doctor": most chest pain in children isn't from the heart | 14 Nov (Dr. Wira) |
| Doctor contact | No contact saved | The hospital's referral number (SPGDT), never a doctor's personal number | 14 Nov |
| Doctor side | Inside the parent's app behind a clinic PIN, then a doctor iPhone with QR transfer | A Mac dashboard; profile sent to the phone with a code; history sent back with a code; no central server | 21 Oct, 23 Oct, 13 Nov |
| Get Help entry | An Emergency button on every screen (HOME-4), then a calm, non-red "Get help" entry (29 Oct mentor) | The final design uses a round red cross button beside the tab bar | Final Figma |
| Name | Olaaf / Olaf | Baymo | 11 Nov (to avoid trademark trouble; "Irama" was also considered) |
| Main button | "Record ECG" | "Start ECG Check" | Final design |

---

## 8. How the design evolved

1. **Lo-fi (mid-Oct):** sketches mapped onto user flow Variation A, with doctor access inside the parent's app. Variation B was a separate doctor phone with QR transfer.
2. **Directions (21–28 Oct):**
   - The persona became a caring nurse at home, "like Baymax".
   - "ECG Recording Tide" (21 Oct) was an early exploration of the recording screen.
   - User flow v2 came on 23 Oct, then the "Home Heart Check" prototypes (v1–v3, 26–28 Oct) around Dr. Winda's first meeting.
3. **Live Recording design:**
   - big time left over a soft wedge that shrinks like a kitchen timer
   - the end time
   - one status line that changes only when something's wrong
   - a movement warning
   - no ECG lines
4. **Prototype v4, "Olaf" (29 Oct, updated 2 Nov):** applied the 29 Oct rules in the team's mid-fi look (aqua wash, white cards, dark-teal buttons).
5. **Hi-fi in HTML, then a reset (early Nov):** after many rounds, the look drifted toward "AI-made and Android".
6. **Move to Figma (9–10 Nov), strictly on Apple's HIG:**
   - A polish audit and the "v2" pass covered all 33 frames: one teal, accessible secondary text instead of a Material 3 token, status shown with symbols and words (not colour alone), 24 pt margins, no glass in the content layer, one button component, consistent words and Rakha's name everywhere, a Stop control while recording, and an iOS switch instead of a checkbox.
   - A "change result" redesign and a showcase slide for presenting.
   - Because Claude edits Figma without SF Pro installed, a small local plugin ("Baymo – Refresh text") re-lays text on a Mac.
7. **Vest pairing:** two pairing options were compared (9 Nov). The final design searches for the vest and shows a Vest Found sheet with Connect or Not My Vest.
8. **Final design (CH7, "✅ Final design (DO NOT CHANGE)"):**
   - iOS 26 Liquid Glass
   - accent teal `#009CA6`
   - illustrations of the mum, child and vest
   - Today and History tabs plus Get Help
   - every screen listed in CLAUDE.md section 5
9. **Reference prototype (19 Nov):** Claude built the whole final design in SwiftUI to check that every flow works. It's at `~/Downloads/Temppp/Baymo` on Ish's Mac. It's a reference only, not the production app.

---

## 9. ML and data history

- **The goal from the brief:** classify abnormal vs normal against the child's own baseline. Captioning (describing the signal) is the long-term wish.
- **Data:**
  - ZZU pediatric ECG dataset (Scientific Data 2025): about 12,000 children aged 0–14
  - adult public datasets
  - RCBE's two adult sample files (13 Nov)
  - no children's data from RCBE yet
- **Sprint 1** tried several approaches; the best was about 86% accuracy.
- **From Sprint 2** the focus was arrhythmia. The target is to catch 95% of arrhythmia recordings. Report false negatives and false alarms, not only accuracy.
- **Combining pieces:** the model judges 10-second pieces. The rule for combining them must lean to safety, so one changed piece isn't outvoted by normal ones (ML-1, with Richard).
- **Signal check (A1),** before and throughout a recording:
  1. Data is arriving.
  2. It looks like an ECG.
  3. Every electrode is sending data.

  Placement itself isn't checked. An unreadable recording never gives a result.
- **What doctors compare:** rate, heart enlargement, wave shape and ST changes against the previous ECG. Silent extra beats (PACs, PVCs) aren't emergencies.
- **Next asks from the doctors (14 Nov):**
  - Read baselines from PDF (PR, QTc) and show them in the dashboard.
  - Say whether a change persists. A persistent change means the ER; a brief one doesn't need it straight away.
- **Questions still open for RCBE:**
  - Does the vest report battery level?
  - Does it have a motion sensor?
  - What's the sample rate of the CSV?
  - Can it report electrode contact?
  - The children's vest concept was sized for ages 1–5 but our users are 3–10. Ask Kak Ulfah (RCBE) about a larger size.

---

## 10. Doctor dashboard history

- **Oct:**
  - A "no separate dashboard" stance for legal and privacy reasons; doctor features lived in the parent's app behind a PIN (one PIN per clinic).
  - Then a separate doctor iPhone with QR transfer and Apple's Network framework (not AirDrop).
  - Pak Ikhsan saw a dashboard of active devices as a later phase.
- **23 Oct:** a separate Mac app was considered, because the doctor needs to review home recordings, set the prescription and update the baseline at each visit.
- **26 Oct:** Dr. Winda said reading on a phone is fine, but she wants separate leads, intervals, the six limb leads and the history.
- **13 Nov concept:**
  - Add a patient and send the profile to the parent's phone with a code, encrypted and decrypted on the phone.
  - At return visits the phone sends history back with a code; ideally the doctor picks how far back.
  - Two transfer options in case one fails.
  - A clean, HIG-based, doctor-focused look.
  - An HTML hi-fi and the Figma "Doctor dashboard (Mac)" page.
  - Still open: old paper baselines. Either build a model to read paper ECGs, or have the doctor record a new baseline.
- **14 Nov feedback:** the requests in CLAUDE.md section 6 (MRN, sex, parent's phone number, diagnosis, verifier, all-leads page, baseline next to each check, once-a-day schedule with phases).

---

## 11. Delivery

- **Sprints** (weekly, in Jira):

  | Sprint | Dates | Focus |
  |---|---|---|
  | 1 | 21–25 Oct | Flow, mid-fi, first models |
  | 2 | 26 Oct–1 Nov | Art direction and hi-fi start; ML on arrhythmia; simulator and saving |
  | 3 | 2–8 Nov | Main hi-fi; build Home, Get Ready and Recording on the simulator; baseline comparison |
  | 4 | 9–15 Nov | A full check end to end on an iPhone with the model on the phone; journal and symptom warnings |
  | 5 | 16–22 Nov | History, reminders, First visit, Profile; fixes; demo ready |

  Feature freeze is Fri 20 Nov, and 23–28 Nov is the buffer week.
- **Jira epics (29 Oct):**
  - 0 Design
  - 1 Result
  - 2 Getting ready and recording
  - 3 Today, first visit and Get Help
  - 4 Logging, history and reminders
  - 5 ML
  - 6 Vest, data and saving
  - 7 Research
- **Feature IDs used in the docs:**

  | Area | IDs |
  |---|---|
  | Result | RES-1 result, RES-2 symptom question, RES-4 follow-up after a change |
  | Recording | REC-1, REC-2 recording screen, REC-4 signal lost, REC-7 record during symptoms |
  | Get Ready | GET-1, SQ-1 |
  | Today | HOME-1, HOME-3, HOME-4 |
  | Symptoms and journal | JOUR-1 symptom, JOUR-2 the day, SYM-1 symptom warnings |
  | History | HIST-1, HIST-2 |
  | Reminders and set-up | REM-1 reminders, SET-1 clinic set-up, SAVE-2 locked set-up, PROF-1 contacts |
  | Input | IN-1 simulator, IN-2 real vest, IN-3 derived leads |
  | Model | ML-1 to ML-3 |

- **PRD acceptance items easy to forget:**
  - **Bahasa Indonesia content was P0.** The app follows the iPhone's language. The final design and the reference prototype are English only.
  - **Recording and results working without internet was P1.**
  - A Home Screen widget and a PDF summary for check-ups were P2.

---

## 12. Things raised earlier that are still unresolved

The 14 Nov list in CLAUDE.md section 10 comes first. These older ones never got a clear answer:
- Would the doctor set reminders and the schedule herself, and should parents see the same information she sees, or less?
- How many false alarms would a family accept, and should the app lean further toward false alarms?
- Is there a scale for how serious a change is, beyond emergency and non-emergency? (Partly answered on 14 Nov: it depends on whether the change persists.)
- Are baselines on paper or in the hospital's system? Both were said on 26 Oct.
- After a "change detected", should the parent confirm they saw a doctor, and should the app log hospital visits? The final design has the "Has Rakha seen a doctor?" card.
- Lying down only, or other positions? (The design assumes lying down, calm and still.)
- Bahasa Indonesia translation, and who checks medical wording in Bahasa.
- Real-vest Bluetooth protocol, packet layout and sample rate.

---

## 13. Where the source material lives

These are Claude docs. Teammates can open them only if Ish shares them.

| Doc | Link |
|---|---|
| Main PRD + Feature PRDs (current) | https://claude.ai/code/artifact/472bd75e-b262-40b2-8744-9e4ab5c925c8 |
| PRD, early version (8–23 Oct) | https://claude.ai/artifact/GRd9GDG6Tc9zLx9toRjfT5 |
| Feature PRDs, early version | https://claude.ai/artifact/9njcfVL7nNtgU4KdrEV5LT |
| Apple mentor session (20 Oct) | https://claude.ai/artifact/4rNXW21f5gEEYW4GkHdheo |
| Dr. Winda meeting summary (26 Oct) | https://claude.ai/artifact/V5YFgf1DrSpoXQXpTExveF |
| Dr. Winda question sheet (26 Oct) | https://claude.ai/artifact/CgpuA52RkkNWJReXfk1gC1 |
| Symptom warnings draft (30 Oct) | https://claude.ai/artifact/8XWkRdHqfrRd8ZETYrBhRf |
| Olaf polish v2 changelog (10 Nov) | https://claude.ai/artifact/4dPzw9ULwqLNoNVFUN34yt |
| Doctor Dashboard hi-fi (13 Nov) | https://claude.ai/artifact/5cMUWzP472VSgxsmcCRV4a |
| Meeting plan (13 Nov) | https://claude.ai/artifact/7QMG2UMkCv4Ktuu8jpa26G |
| Dr. Winda meeting notes (14 Nov) | https://claude.ai/artifact/TjZToD2ByYY5gUEQJ5NJb8 |

Elsewhere:
- **The team's Miro board** has the research.
- **Figma file `WOlrrPfQ0iQVWfxDpidCqv`** has the designs.
- **RCBE's vest paper** is a confidential preprint, for the team only. Don't copy it into the repo.
