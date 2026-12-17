# Patient baseline and saved-ECG analysis

This stage adds the lifecycle and persistence around future ECG analysis. **No ML model is bundled or loaded**, and no prototype rule is substituted for it. The normal app continues to save new ECGs as `notAnalyzed`.

## Patient flow

- **Profile → Patient baseline** shows the active reference and every saved version. Add a baseline from an existing ECG or import CSV, review the signal and patient, then explicitly select **Use as baseline**.
- Each addition creates a new immutable version with a UUID, patient UUID, sequential version number, date, label, origin, source entry ID/file name and an independent copy of the original signal. Choosing an earlier version changes only the active selection. Clearing that selection retains all versions.
- Baseline selection is not a statement that the ECG is normal or clinically approved. Test and imported origins remain visible. The app does not automatically choose the latest recording as baseline.
- Deleting the original History entry does not delete its baseline copy. **Privacy & data → Delete all data** removes all reference versions and analysis attempts and starts a new patient identity.
- **Profile → Saved ECG analysis**, and the analysis card on each recording, show the current analysis state. **Reprocess saved ECG** appends a new attempt using the baseline selected at request time. Previous attempts remain available.
- **Reprocess all saved ECGs** does the same for the library after confirmation. Requests already queued or running are not duplicated.

## Lifecycle

Acquisition and analysis are separate. `DemoStore.save` writes the original ECG before requesting analysis. A storage failure blocks the request and exposes the existing Retry saving workflow. Model failure, missing input or cancellation never remove the original signal, alter notes/symptoms, or overwrite a previous recording status.

| State | Meaning / next action |
|---|---|
| Not requested | No attempt exists. Request analysis of this saved ECG. |
| Queued | A durable request exists; its baseline and engine revision are already pinned. |
| Analysing | The worker is checking input or executing an injected engine. |
| Baseline needed | No active reference was selected at request time. Select one, then reprocess. |
| Model not connected | Signal and baseline exist, but no engine is installed. This is the expected result in this release. |
| Analysis could not finish | Technical failure, such as a missing/corrupt original or engine error. The attempt has a machine-readable failure code. |
| Analysis completed | Reserved for a future engine's successful output. Exercised only with test doubles in automated tests. |
| Analysis cancelled | Explicit cancellation; the source ECG remains saved. |
| Analysis interrupted | The app closed with pending work, or execution stopped. Reprocessing creates a new attempt. |

A process restart marks persisted queued/running attempts as interrupted; it does not assume they succeeded and does not silently rerun them. A cancellation or deletion prevents a late engine response from resurrecting a result. Deleting all data also invalidates the old worker generation and creates a new patient UUID.

## Implementation and persistence

- `PatientBaselineVersion`, `ECGAnalysisAttempt`, `ECGAnalysisInput`, `AnalysisEngineVersion` and the throwing `SavedECGAnalyzing` interface live in `ECG/Analysis/AnalysisModels.swift`.
- The store owns analysis tasks so navigating away from the screen does not cancel processing. The engine is called off the main actor; cancellation is forwarded. The engine instance must keep its model and preprocessing revision fixed for its lifetime.
- Each attempt records patient/entry/signal IDs, baseline UUID/version, request/start/finish times, model/preprocessing revision when available, state, technical failure code and optional output. Baseline changes never change an already requested attempt.
- `ECGSignalIntegrity` performs structural checks only: finite values, valid rates/duration, nonempty channels and unique lead names. Clinical quality eligibility, resampling and model-specific compatibility remain part of the future agreed model contract.
- `SchemaV4` adds patient identity, active baseline selection and dedicated records for immutable references and analysis attempts. V2 → V3 → V4 migrations retain the existing `ECG-2.store` and original ECG blobs. The previous schema definitions remain frozen.
- Existing profiles gain a stable patient UUID. An existing legacy reference with a usable raw signal is adopted as version 1 once. Historical statuses and notes remain unchanged. `SavedPlan.baseline` and the original `RecordingAnalyzer` are retained for legacy prototype consumers; the new workflow uses `activeBaseline` and `SavedECGAnalyzing`.
- Full JSON export is now format 2, including references and attempts. Optional new fields allow old format-1 archives/model values to decode. There is no archive-import UI in this release. ECG CSV export still carries the signal rather than the whole analysis history.

## Core ML handoff

Implement `SavedECGAnalyzing` only after agreeing the model contract. Its input contains the immutable current recording and baseline plus identifiers for traceability; identifiers are not automatically model features. The adapter owns versioned preprocessing, quality eligibility and inference. An engine/runtime error throws and becomes a technical failure, never an ECG classification.

The output boundary distinguishes baseline-relative change, inconclusive comparison and not-assessable input. It does not map scores to the app's old `RecordingStatus` or emergency actions. Before exposing real model results, agree score semantics, clinical action policy, model-specific eligibility and the UI with the responsible team. A completed test double is never enabled in the normal app.

Required handoff remains: executable Core ML package, exact tensor names/types/shapes, lead order, units, sample rate, windowing/preprocessing, baseline eligibility, output definitions and golden input/output fixtures. None of those are guessed from the simulator's acquisition settings.

## Verification

`AnalysisWorkflowTests` covers raw persistence before processing, missing model/baseline, version selection, reference copies surviving source deletion, baseline pinning, retry/history, separate technical failures, duplicate requests, cancellation/deletion with a late result, app-restart recovery, export/delete-all, blocked storage and migration from V3. Existing V2 migration and simulator network tests remain enabled.

`AnalysisWorkflowUITests` exercises fresh setup → record → baseline-needed state → choose saved reference → import a second version → reactivate version 1 → reprocess → model-unavailable state → attempt history → relaunch → clear reference → another attempt. It uses the isolated UI-test store and the existing bundled CSV-picker fixture.
