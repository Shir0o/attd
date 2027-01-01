# Changelog

## [1.25.4](https://github.com/Shir0o/attd/compare/v1.25.3...v1.25.4) (2027-01-01)


### Bug Fixes

* **ui:** avoid truncating session summary on compact screens ([#440](https://github.com/Shir0o/attd/issues/440)) ([3aac8a6](https://github.com/Shir0o/attd/commit/3aac8a6aee7830f88f9cf83666ab7f879bf2e474))

## [1.25.3](https://github.com/Shir0o/attd/compare/v1.25.2...v1.25.3) (2027-01-01)


### Bug Fixes

* **privacy:** clear stale secrets on launch and hide reminder text ([#438](https://github.com/Shir0o/attd/issues/438)) ([5e234d3](https://github.com/Shir0o/attd/commit/5e234d3142adb4f6e02031f3ddd265efe5a5b956))

## [1.25.2](https://github.com/Shir0o/attd/compare/v1.25.1...v1.25.2) (2026-12-31)


### Bug Fixes

* **mcp:** update ws to &gt;=8.23.4 (alerts [#2](https://github.com/Shir0o/attd/issues/2), [#3](https://github.com/Shir0o/attd/issues/3)) ([#436](https://github.com/Shir0o/attd/issues/436)) ([91be1d2](https://github.com/Shir0o/attd/commit/91be1d2ea2180f4640acb330c7603c8b09ca2f3e))


### Build System

* **deps:** bump workmanager ([#428](https://github.com/Shir0o/attd/issues/428)) ([917a573](https://github.com/Shir0o/attd/commit/917a573b463e396d1cfde8cf3336c1372f1da7d6))

## [1.25.1](https://github.com/Shir0o/attd/compare/v1.25.0...v1.25.1) (2026-12-31)


### Bug Fixes

* **ui:** show the name in the "added · Here" message ([#432](https://github.com/Shir0o/attd/issues/432)) ([9502f36](https://github.com/Shir0o/attd/commit/9502f360fe6b18bf9d036f7a244c2ef02c980e38))

## [1.25.0](https://github.com/Shir0o/attd/compare/v1.24.21...v1.25.0) (2026-12-31)


### Features

* **attendance:** match a guest to an existing member ([#433](https://github.com/Shir0o/attd/issues/433)) ([8be4863](https://github.com/Shir0o/attd/commit/8be4863492633fed0c1fb5c93e57d01a38cc202c))

## [1.24.21](https://github.com/Shir0o/attd/compare/v1.24.20...v1.24.21) (2026-12-29)


### Bug Fixes

* **ui:** compact historical accuracy dialog on small screens ([#430](https://github.com/Shir0o/attd/issues/430)) ([afe7814](https://github.com/Shir0o/attd/commit/afe7814decae4e6c1d34259960411fb1feee04a1))

## [1.24.20](https://github.com/Shir0o/attd/compare/v1.24.19...v1.24.20) (2026-12-29)


### Build System

* **deps:** bump the actions group with 2 updates ([#427](https://github.com/Shir0o/attd/issues/427)) ([50087dc](https://github.com/Shir0o/attd/commit/50087dcb5314e1cf7595d2133979d46a4e9312e0))

## [1.24.19](https://github.com/Shir0o/attd/compare/v1.24.18...v1.24.19) (2026-12-29)


### Bug Fixes

* **privacy:** exclude iOS local data and settings from backups (closes [#423](https://github.com/Shir0o/attd/issues/423)) ([#425](https://github.com/Shir0o/attd/issues/425)) ([8e350b3](https://github.com/Shir0o/attd/commit/8e350b3cd9f54fc018bbeb8934bdf9f237f0d408))

## [1.24.18](https://github.com/Shir0o/attd/compare/v1.24.17...v1.24.18) (2026-12-28)


### Bug Fixes

* **privacy:** sync policy disclosures, harden OAuth worker, pin Maestro ([#422](https://github.com/Shir0o/attd/issues/422)) ([0552d73](https://github.com/Shir0o/attd/commit/0552d7398ebcb7a3306576dd6528e71d6b362bd9))

## [1.24.17](https://github.com/Shir0o/attd/compare/v1.24.16...v1.24.17) (2026-12-27)


### Bug Fixes

* stop the main screen from reloading until the app runs out of memory ([#420](https://github.com/Shir0o/attd/issues/420)) ([a7be8d5](https://github.com/Shir0o/attd/commit/a7be8d5f80f80e38ede7c85361f94b398a40bf31))

## [1.24.16](https://github.com/Shir0o/attd/compare/v1.24.15...v1.24.16) (2026-12-27)


### Bug Fixes

* **privacy:** exclude Android 12+ device transfer and cloud backups ([#418](https://github.com/Shir0o/attd/issues/418)) ([c43abec](https://github.com/Shir0o/attd/commit/c43abec547f14e25ca578ecaf51ebc0f03f9a96d))

## [1.24.15](https://github.com/Shir0o/attd/compare/v1.24.14...v1.24.15) (2026-12-26)


### Bug Fixes

* **privacy:** authenticate Apps Script sync and prune tombstone backups ([#416](https://github.com/Shir0o/attd/issues/416)) ([2356368](https://github.com/Shir0o/attd/commit/23563687dcccbd14d3d35fa8bd92da7272069a7d))

## [1.24.14](https://github.com/Shir0o/attd/compare/v1.24.13...v1.24.14) (2026-12-26)


### Bug Fixes

* **privacy:** disable redirects, guard debug logs, sync policy label ([#414](https://github.com/Shir0o/attd/issues/414)) ([f06f14f](https://github.com/Shir0o/attd/commit/f06f14f5f4782ba698bd1a4c5625674105b5ac65))
* **privacy:** disclose 90-day soft-delete tombstone retention ([#411](https://github.com/Shir0o/attd/issues/411)) ([230ed3e](https://github.com/Shir0o/attd/commit/230ed3e481267eaa1293771db919a50ef60c5a35))
* **ui:** stack time and frequency on compact viewports ([#415](https://github.com/Shir0o/attd/issues/415)) ([5f23e3c](https://github.com/Shir0o/attd/commit/5f23e3c2d5d15305c3baa2dc5ccf5d29c948de3d))

## [1.24.13](https://github.com/Shir0o/attd/compare/v1.24.12...v1.24.13) (2026-12-22)


### Bug Fixes

* **privacy:** correct token fallback disclosure and disclose local storage (closes [#405](https://github.com/Shir0o/attd/issues/405)) ([#409](https://github.com/Shir0o/attd/issues/409)) ([aef9ec1](https://github.com/Shir0o/attd/commit/aef9ec1b4383f6db63bede4649e5690fcd58669d))

## [1.24.12](https://github.com/Shir0o/attd/compare/v1.24.11...v1.24.12) (2026-12-22)


### Bug Fixes

* **privacy:** block sync redirects, gate logs, temp zip, copy ([#406](https://github.com/Shir0o/attd/issues/406)) ([b7ed093](https://github.com/Shir0o/attd/commit/b7ed0936d69c4f084ff85094f434cd46a37a28d4))
* **ui:** unify Settings toggles with ConvToggle and add row spacing ([#408](https://github.com/Shir0o/attd/issues/408)) ([ad3a613](https://github.com/Shir0o/attd/commit/ad3a613f865fd203881ad43e6f5affe6041f1647))

## [1.24.11](https://github.com/Shir0o/attd/compare/v1.24.10...v1.24.11) (2026-12-22)


### Build System

* **deps:** bump the actions group with 5 updates ([#402](https://github.com/Shir0o/attd/issues/402)) ([b22577d](https://github.com/Shir0o/attd/commit/b22577d4045a775312b116e0f1764ff7f2174084))
* **deps:** bump the flutter-dependencies group with 6 updates ([#403](https://github.com/Shir0o/attd/issues/403)) ([9f6d54e](https://github.com/Shir0o/attd/commit/9f6d54ec8ded716e3549975245fb6034d4f27f90))

## [1.24.10](https://github.com/Shir0o/attd/compare/v1.24.9...v1.24.10) (2026-12-19)


### Bug Fixes

* **privacy:** harden backup ZIP restore and token store fallback ([#400](https://github.com/Shir0o/attd/issues/400)) ([c46e457](https://github.com/Shir0o/attd/commit/c46e4573211ffdb1379b8c2ab19f68a472a32ff4))

## [1.24.9](https://github.com/Shir0o/attd/compare/v1.24.8...v1.24.9) (2026-12-17)


### Bug Fixes

* **privacy:** scrub release logs, clean up exported files, fix in-app policy link (closes [#391](https://github.com/Shir0o/attd/issues/391)) ([#398](https://github.com/Shir0o/attd/issues/398)) ([8b3a666](https://github.com/Shir0o/attd/commit/8b3a6660e1f854ad62ae058e60b9e7008ef7a7de))

## [1.24.8](https://github.com/Shir0o/attd/compare/v1.24.7...v1.24.8) (2026-12-17)


### Bug Fixes

* cancel today's attendance reminder once attendance is taken ([#395](https://github.com/Shir0o/attd/issues/395)) ([bf3c776](https://github.com/Shir0o/attd/commit/bf3c77602fdebf07675b08be616e1088eb8d326a))

## [1.24.7](https://github.com/Shir0o/attd/compare/v1.24.6...v1.24.7) (2026-12-17)


### Bug Fixes

* hide check-on line in event history and refresh hub after discard ([#394](https://github.com/Shir0o/attd/issues/394)) ([dce472a](https://github.com/Shir0o/attd/commit/dce472a0a0e50cd8cbeedf038c2a9f14da913d40))

## [1.24.6](https://github.com/Shir0o/attd/compare/v1.24.5...v1.24.6) (2026-12-16)


### Bug Fixes

* **ui:** hide empty status section headers in roster list ([#389](https://github.com/Shir0o/attd/issues/389)) ([8131bc6](https://github.com/Shir0o/attd/commit/8131bc6706e901cbfe94ca0a59b511c38fcc611e))

## [1.24.5](https://github.com/Shir0o/attd/compare/v1.24.4...v1.24.5) (2026-12-16)


### Bug Fixes

* **security:** store CISA token in secure storage and align privacy policies ([#387](https://github.com/Shir0o/attd/issues/387)) ([483b2b9](https://github.com/Shir0o/attd/commit/483b2b90b2914f45321f2f735d5594bfe81a9ecb))

## [1.24.4](https://github.com/Shir0o/attd/compare/v1.24.3...v1.24.4) (2026-12-15)


### Bug Fixes

* **privacy:** redact logs, require HTTPS sync, gate Crashlytics, disable backup ([#383](https://github.com/Shir0o/attd/issues/383)) ([dca358e](https://github.com/Shir0o/attd/commit/dca358e96b7ab99a95f3fda8d7edd900c0b1f429))

## [1.24.3](https://github.com/Shir0o/attd/compare/v1.24.2...v1.24.3) (2026-12-15)


### Build System

* **deps:** bump the actions group with 3 updates ([#379](https://github.com/Shir0o/attd/issues/379)) ([893df53](https://github.com/Shir0o/attd/commit/893df53fccb0acf31b78867ed787604b88c8bac9))

## [1.24.2](https://github.com/Shir0o/attd/compare/v1.24.1...v1.24.2) (2026-12-15)


### Build System

* **deps:** bump the flutter-dependencies group with 3 updates ([#380](https://github.com/Shir0o/attd/issues/380)) ([f368759](https://github.com/Shir0o/attd/commit/f368759763efef9e1d0e6ac0e03c392dd72b9146))

## [1.24.1](https://github.com/Shir0o/attd/compare/v1.24.0...v1.24.1) (2026-12-15)


### Bug Fixes

* **mcp:** call fetch unbound so Drive reads work on Workers ([#376](https://github.com/Shir0o/attd/issues/376)) ([4387717](https://github.com/Shir0o/attd/commit/4387717f6cf875946840bb595b522a769c4c27d4))
* **mcp:** format legacy event times as HH:MM ([#378](https://github.com/Shir0o/attd/issues/378)) ([5d05585](https://github.com/Shir0o/attd/commit/5d05585656ce3b7abde938e7a3d348ee24887183))

## [1.24.0](https://github.com/Shir0o/attd/compare/v1.23.5...v1.24.0) (2026-12-14)


### Features

* **mcp:** read-write Claude connector ([#374](https://github.com/Shir0o/attd/issues/374)) ([7c9da19](https://github.com/Shir0o/attd/commit/7c9da197a82af0a437765adc27f1f9d289aa4a9e))

## [1.23.5](https://github.com/Shir0o/attd/compare/v1.23.4...v1.23.5) (2026-12-14)


### Bug Fixes

* **events:** stop cached reads from re-emitting events ([#371](https://github.com/Shir0o/attd/issues/371)) ([e25884d](https://github.com/Shir0o/attd/commit/e25884dfaa8e311354ab83d1416d6f2b2a84aa09))
* **reminders:** register notification receivers, schedule inexact ([#372](https://github.com/Shir0o/attd/issues/372)) ([6ba1dd6](https://github.com/Shir0o/attd/commit/6ba1dd683e63e94441fc3a30de6ae78df462d0f6))

## [1.23.4](https://github.com/Shir0o/attd/compare/v1.23.3...v1.23.4) (2026-12-13)


### Bug Fixes

* **release:** ship .env again so the app gets past the launch screen ([#369](https://github.com/Shir0o/attd/issues/369)) ([da878c8](https://github.com/Shir0o/attd/commit/da878c85fa39cbc194d45fac3749ebffe5fa50d1))

## [1.23.3](https://github.com/Shir0o/attd/compare/v1.23.2...v1.23.3) (2026-12-12)


### Build System

* **android:** compile against API 37 and enable desugaring ([#366](https://github.com/Shir0o/attd/issues/366)) ([54eb5a1](https://github.com/Shir0o/attd/commit/54eb5a19b29ae1ec0fa05b72ce9c00c55d467cd1))

## [1.23.2](https://github.com/Shir0o/attd/compare/v1.23.1...v1.23.2) (2026-12-12)


### Build System

* **android:** upgrade Android Gradle Plugin to 9.1.1 ([#364](https://github.com/Shir0o/attd/issues/364)) ([3b54037](https://github.com/Shir0o/attd/commit/3b5403755454aa38a265ab211e07884990bbb95e))

## [1.23.1](https://github.com/Shir0o/attd/compare/v1.23.0...v1.23.1) (2026-12-12)


### Bug Fixes

* **release:** publish build-system fixes in patch releases ([#362](https://github.com/Shir0o/attd/issues/362)) ([d7cfdb2](https://github.com/Shir0o/attd/commit/d7cfdb24490c486cb453f8741349059acccd70df))


### Build System

* **android:** upgrade Gradle wrapper to 9.3.1 ([#361](https://github.com/Shir0o/attd/issues/361)) ([85ad7e1](https://github.com/Shir0o/attd/commit/85ad7e140726cfdb1bb692db9dc55dd1d529777c))

## [1.23.0](https://github.com/Shir0o/attd/compare/v1.22.4...v1.23.0) (2026-12-12)


### Features

* **settings:** restore a local attendance backup (closes [#91](https://github.com/Shir0o/attd/issues/91)) ([#359](https://github.com/Shir0o/attd/issues/359)) ([50a8f42](https://github.com/Shir0o/attd/commit/50a8f42b1ad339712ec737412453be487684d224))

## [1.22.4](https://github.com/Shir0o/attd/compare/v1.22.3...v1.22.4) (2026-12-10)


### Bug Fixes

* **ui:** make historical accuracy dialog scrollable and themed ([#357](https://github.com/Shir0o/attd/issues/357)) ([c28b9a3](https://github.com/Shir0o/attd/commit/c28b9a3f83529d577bfcedbd114978b1a0e65bac))

## [1.22.3](https://github.com/Shir0o/attd/compare/v1.22.2...v1.22.3) (2026-12-05)


### Bug Fixes

* **ui:** prevent add-member pill clipping at large text scales ([#354](https://github.com/Shir0o/attd/issues/354)) ([e1ce214](https://github.com/Shir0o/attd/commit/e1ce21491fd50ae15134c93e10572336a4e6fcb8))

## [1.22.2](https://github.com/Shir0o/attd/compare/v1.22.1...v1.22.2) (2026-11-29)


### Bug Fixes

* **ui:** fix narrow settings row, coral absentInk, and UI/UX audit ([#350](https://github.com/Shir0o/attd/issues/350)) ([6ec9cce](https://github.com/Shir0o/attd/commit/6ec9cce0a840bd93bf196c3944106e0d83d98b97))

## [1.22.1](https://github.com/Shir0o/attd/compare/v1.22.0...v1.22.1) (2026-11-21)


### Bug Fixes

* **ui:** enforce WCAG AA contrast on hub section counts and darkInk3 ([#346](https://github.com/Shir0o/attd/issues/346)) ([09aba18](https://github.com/Shir0o/attd/commit/09aba181ab00a6425059e09bba7258ef19ccbd99))

## [1.22.0](https://github.com/Shir0o/attd/compare/v1.21.0...v1.22.0) (2026-11-18)


### Features

* **handoff:** one-shot event handoff replaces Drive sharing ([#340](https://github.com/Shir0o/attd/issues/340)) ([3104e2b](https://github.com/Shir0o/attd/commit/3104e2bf4c46fec0c676f9d83329e60fb458e71f))


### Bug Fixes

* **onboarding:** show the name grid on the first slide ([#342](https://github.com/Shir0o/attd/issues/342)) ([c017de9](https://github.com/Shir0o/attd/commit/c017de9ca7fb2d258dfef776538546503211a58e))


### Refactoring

* **attendance:** remove unused family repository methods ([#341](https://github.com/Shir0o/attd/issues/341)) ([ef4eac2](https://github.com/Shir0o/attd/commit/ef4eac261c7b2e8db4242616caf8a1c9f81ee656))
* **families:** remove the Families feature ([#339](https://github.com/Shir0o/attd/issues/339)) ([af3ed48](https://github.com/Shir0o/attd/commit/af3ed483731e683a6b11fe2e1e0859e6c2c68b82))
* **hub:** trim event menu, add flag-again, drop dead reports ([#337](https://github.com/Shir0o/attd/issues/337)) ([e30d0f1](https://github.com/Shir0o/attd/commit/e30d0f14fa1f8aa8817c6a2f43a2a102e2bcf80a))

## [1.21.0](https://github.com/Shir0o/attd/compare/v1.20.4...v1.21.0) (2026-11-16)


### Features

* **attendance:** alphabetical grid with side letter strip ([#327](https://github.com/Shir0o/attd/issues/327)) ([3871288](https://github.com/Shir0o/attd/commit/3871288ce2978c5e29d492694614f36578f2e4e2))
* **checkon:** who to check on replaces Insights ([#326](https://github.com/Shir0o/attd/issues/326)) ([8973162](https://github.com/Shir0o/attd/commit/8973162bf4b2c8066d139f2f80d2774cc9e16585))


### Refactoring

* **settings:** always-on auto-sync, hide developer-only tools ([#329](https://github.com/Shir0o/attd/issues/329)) ([5bf279e](https://github.com/Shir0o/attd/commit/5bf279e8d9ae1132af5ebc66dc47e92b0003cce4))

## [1.20.4](https://github.com/Shir0o/attd/compare/v1.20.3...v1.20.4) (2026-11-15)


### Bug Fixes

* **ui:** add fab scroll clearance and event menu drag handle ([#323](https://github.com/Shir0o/attd/issues/323)) ([ae80e4c](https://github.com/Shir0o/attd/commit/ae80e4cf237e8bc2d8a7f0e269911c9690cbda5a))

## [1.20.3](https://github.com/Shir0o/attd/compare/v1.20.2...v1.20.3) (2026-11-14)


### Bug Fixes

* **ui:** resolve WCAG AA contrast on ink3 and destructive actions ([#320](https://github.com/Shir0o/attd/issues/320)) ([fc38ef8](https://github.com/Shir0o/attd/commit/fc38ef8e51ff3d345d74000dd4860e0f47566a21))

## [1.20.2](https://github.com/Shir0o/attd/compare/v1.20.1...v1.20.2) (2026-11-12)


### Bug Fixes

* **ui:** ensure weekday chips meet 48dp tap target and WCAG contrast ([#318](https://github.com/Shir0o/attd/issues/318)) ([596395b](https://github.com/Shir0o/attd/commit/596395bf5d89799e4b6425a4e40ca513ea4c6db7))

## [1.20.1](https://github.com/Shir0o/attd/compare/v1.20.0...v1.20.1) (2026-11-11)


### Bug Fixes

* **ui:** prevent eyebrow mid-word wrap and pluralize insights sessions ([#316](https://github.com/Shir0o/attd/issues/316)) ([c9b82fd](https://github.com/Shir0o/attd/commit/c9b82fdd0f9ea7d734db337a1fc0ec2d22c625c5))

## [1.20.0](https://github.com/Shir0o/attd/compare/v1.19.0...v1.20.0) (2026-11-10)


### Features

* **reminders:** request notification permissions ([#309](https://github.com/Shir0o/attd/issues/309)) ([#310](https://github.com/Shir0o/attd/issues/310)) ([f897ded](https://github.com/Shir0o/attd/commit/f897dedf1e55d8ce8250a6d3d5c79ac10ca15283))


### Bug Fixes

* **ui:** enforce 48dp min tap target and tooltips on icon buttons ([#315](https://github.com/Shir0o/attd/issues/315)) ([4ded6c0](https://github.com/Shir0o/attd/commit/4ded6c057095bd24b7e666b39c4ba1887b19243f))

## [1.19.0](https://github.com/Shir0o/attd/compare/v1.18.3...v1.19.0) (2026-11-06)


### Features

* **settings:** hide the CISA integration behind a version tap ([#308](https://github.com/Shir0o/attd/issues/308)) ([731b83e](https://github.com/Shir0o/attd/commit/731b83ed3d90f9a57be63386ff2ee4aa4945149e))


### Performance

* use cached displayNameLowercase in add member sheet filtering ([#298](https://github.com/Shir0o/attd/issues/298)) ([43de1d4](https://github.com/Shir0o/attd/commit/43de1d44b6420561b1a7f6de4e0770e569a922a6))

## [1.18.3](https://github.com/Shir0o/attd/compare/v1.18.2...v1.18.3) (2026-11-03)


### Bug Fixes

* **hub:** keep recorded status across DST transitions ([#303](https://github.com/Shir0o/attd/issues/303)) ([927f93b](https://github.com/Shir0o/attd/commit/927f93b6a248881bed7b8fcbf61325dd35f8f4e0))


### Performance

* optimize roster search matching using cached lowercase names ([#295](https://github.com/Shir0o/attd/issues/295)) ([74d5de9](https://github.com/Shir0o/attd/commit/74d5de92f3a5fe593674e33c71915764d05ff7fc))

## [1.18.2](https://github.com/Shir0o/attd/compare/v1.18.1...v1.18.2) (2026-10-27)


### Bug Fixes

* **ci:** add explicit read-only workflow permissions (alert [#1](https://github.com/Shir0o/attd/issues/1)) ([#293](https://github.com/Shir0o/attd/issues/293)) ([4d30933](https://github.com/Shir0o/attd/commit/4d30933adfb51084e6eab5659c13720ae69f5126))


### Performance

* optimize member table sort comparator in InsightsPage ([#290](https://github.com/Shir0o/attd/issues/290)) ([6cf76e2](https://github.com/Shir0o/attd/commit/6cf76e2eef4809f7df2291b301eca02c966ff007))

## [1.18.1](https://github.com/Shir0o/attd/compare/v1.18.0...v1.18.1) (2026-10-26)


### Bug Fixes

* **attendance:** preserve marking session on push to summary ([#288](https://github.com/Shir0o/attd/issues/288)) ([3704bae](https://github.com/Shir0o/attd/commit/3704bae96f8f4557ae3da5a4f77cf2ff4ef092c9))

## [1.18.0](https://github.com/Shir0o/attd/compare/v1.17.0...v1.18.0) (2026-10-26)


### Features

* **reminders:** add attendance reminder notifications (closes [#284](https://github.com/Shir0o/attd/issues/284)) ([#285](https://github.com/Shir0o/attd/issues/285)) ([238d336](https://github.com/Shir0o/attd/commit/238d336d590ad452879977146c336a53b8fa63ac))

## [1.17.0](https://github.com/Shir0o/attd/compare/v1.16.1...v1.17.0) (2026-10-24)


### Features

* **design:** bundle fonts locally & disable CDN fetching (closes [#197](https://github.com/Shir0o/attd/issues/197)) ([#280](https://github.com/Shir0o/attd/issues/280)) ([8c6664f](https://github.com/Shir0o/attd/commit/8c6664ffc26551526d2a7ccb35d008276140467e))
* **onboarding:** add coordinator age affirmation (closes [#277](https://github.com/Shir0o/attd/issues/277)) ([#281](https://github.com/Shir0o/attd/issues/281)) ([c5a01a3](https://github.com/Shir0o/attd/commit/c5a01a3e8498b2179f6b1b22a0aca55e12ed8234))


### Performance

* cache lowercase member names in sort comparators ([#273](https://github.com/Shir0o/attd/issues/273)) ([bd5c48e](https://github.com/Shir0o/attd/commit/bd5c48e768aa12b49929ca1011a6d0e6c617b86b))

## [1.16.1](https://github.com/Shir0o/attd/compare/v1.16.0...v1.16.1) (2026-10-24)


### Bug Fixes

* **design:** style snackbars with convocation tokens (closes [#251](https://github.com/Shir0o/attd/issues/251)) ([#274](https://github.com/Shir0o/attd/issues/274)) ([d33528a](https://github.com/Shir0o/attd/commit/d33528a1da2d4692577bda4fc1b704af98c12193))

## [1.16.0](https://github.com/Shir0o/attd/compare/v1.15.0...v1.16.0) (2026-10-23)


### Features

* **backup:** show snapshot item changes and thin history ([#272](https://github.com/Shir0o/attd/issues/272)) ([cd51e99](https://github.com/Shir0o/attd/commit/cd51e990addf99e237da32072854fc4a62482cf3))


### Bug Fixes

* **events:** sync session history to renamed events and keep settings on edit ([#270](https://github.com/Shir0o/attd/issues/270)) ([56ee343](https://github.com/Shir0o/attd/commit/56ee34340e10b1c9196354ad0ba95fb837aa8609))

## [1.15.0](https://github.com/Shir0o/attd/compare/v1.14.0...v1.15.0) (2026-10-23)


### Features

* **design:** unify search bar and remove focus border ([#269](https://github.com/Shir0o/attd/issues/269)) ([2229ac1](https://github.com/Shir0o/attd/commit/2229ac1e46854c77b17e4acf9a83eb666e21259c))


### Performance

* optimize ActiveRosterIndex query lowercasing and cached name matching ([#262](https://github.com/Shir0o/attd/issues/262)) ([21eba09](https://github.com/Shir0o/attd/commit/21eba091568acfefa1d61cd3e93f6ec89d1d2722))
* optimize soft deleted pruning in LocalJsonAttendanceRepository ([#268](https://github.com/Shir0o/attd/issues/268)) ([6076489](https://github.com/Shir0o/attd/commit/6076489af96270ee52da4a9854fb70eda94a9fad))

## [1.14.0](https://github.com/Shir0o/attd/compare/v1.13.0...v1.14.0) (2026-10-22)


### Features

* **settings:** repair historical event session titles ([#264](https://github.com/Shir0o/attd/issues/264)) ([85af76a](https://github.com/Shir0o/attd/commit/85af76a9797b54a7a0831a202fdc7fe7220e6c86))

## [1.13.0](https://github.com/Shir0o/attd/compare/v1.12.3...v1.13.0) (2026-10-22)


### Features

* **settings:** add id-safe duplicate member cleanup ([#263](https://github.com/Shir0o/attd/issues/263)) ([2e9c516](https://github.com/Shir0o/attd/commit/2e9c51657ab3b71d7f1afac516455f13100d7af7))


### Bug Fixes

* **attendance:** fast marking search shows each person once, including session guests ([#260](https://github.com/Shir0o/attd/issues/260)) ([63311c7](https://github.com/Shir0o/attd/commit/63311c7750cab5ff84573296debaf769d082804e))
