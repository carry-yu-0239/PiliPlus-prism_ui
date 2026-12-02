# Local Prism patch ledger

Frozen upstream: `5d8ed7ab674ed2011adf94a7e41aff6d705e9cb6`.

| Patch | Files | Purpose | Test / removal criterion |
| --- | --- | --- | --- |
| VP-01 (partial) | `lib/navigation_dock.dart` | `onReselected`, activation feedback, one foreground badge and merged semantics; drag returning to current identity is not a reselect | Run touch/keyboard/semantics/drag cancellation tests and verify no duplicate feedback before G1/G3. |
| VP-02 (partial) | `lib/motion_scope.dart`, `lib/context.dart`, `lib/prism_ui.dart`, `lib/navigation_dock.dart`, `lib/popup.dart`, `lib/snap_sheet.dart` | Inherited reduce-motion and haptics policy; clear Dock/ElasticPress decoration on reduced, gate Popup selection/dwell feedback, settle submenu and detent springs on reduced | New native regression tests are pending CI; route-level Popup/Alert/SnapSheet presentation and source cleanup still require coverage. Remove if upstream provides equivalent scope. |
| VP-04 (partial) | `lib/liquid_glass.dart` | Idempotent non-blocking `ensureLoaded`, read-only renderer flag, loading/ready/failed state and opt-in numeric capture/held counters; reuses upstream loader | Test first-pane-free load, Off during load and terminal failure; numeric no-image counters added, GPU/real profile evidence outstanding. |
| VP-05 (partial) | `lib/theme_data.dart`, `lib/typography.dart` | Nullable absolute font weight overrides with central resolver, used in typography and Alert's explicit w500; existing Prism tiers untouched when null | Test body/header/custom and audit explicit component overrides. |
| VP-07 (partial) | `lib/popup.dart`, `lib/dialog.dart`, `lib/snap_sheet.dart`, `lib/sheet.dart`, `lib/form_sheet.dart`, `lib/side_sheet.dart` | Capture caller `InheritedTheme` into the target Navigator route; preserve original route/result ownership and update popup transition material in captured context | Mixed GetMaterialApp source-dark/root-light test, Off/reduced runtime test, nested Navigator and route lifecycle; do not change unrelated ambient policies. |
| VP-03 | `lib/measure.dart` | Support TextScaler and inherited text direction without breaking legacy constructor | Compare RTL/explicit direction and non-linear TextScaler in package tests; remove when upstream exposes equivalent. |

VP-07 has source-to-Navigator inherited-theme capture implemented for anchored Popup, Alert, SnapSheet, FormSheet and SideSheet, with the GetMaterialApp mixed harness pending CI and runtime theme-switch evidence. VP-01/02/04/05 and VP-07 remain partial and may not satisfy G1. Keep all original spring descriptions and shaders unchanged; update this ledger when each patch gains automated and device evidence.
