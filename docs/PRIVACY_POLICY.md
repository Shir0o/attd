---
layout: default
title: Privacy Policy
---

# 🛡 Privacy Policy

**Effective Date:** December 29, 2026

Thank you for choosing **Attendance Tracker**. This Privacy Policy explains what information the app handles, where it goes, and the choices you have. It covers the Android and iOS app and the optional Claude connector in this repository.

**In short:** your attendance data is stored on your device. It leaves your device only when you turn on a feature that sends it somewhere you choose: your own Google Drive, your own Google Apps Script, a CISA Campus Work Tracker you configure, a file you share, or crash reports you opt in to. We do not run a server that stores your attendance data, we do not sell or share personal information, and the app has no advertising or analytics.

## 1. Data the App Handles

### Attendance Data
The core of the app is member lists and attendance for events: names, event titles, schedules, dates, attendance marks and any notes you add. This data is **stored locally on your device** as plain, unencrypted JSON files in the app's documents folder (sessions, events and member records), so anyone with access to your device's file system can read it. The app excludes this data from automatic device backups, as described under Device backups below. We do not have access to it unless you send it somewhere yourself, as described below. If you record other people's attendance, you are responsible for having a reason to keep their information and for honoring their requests about it.

### Handoff Files
If you choose **Hand off** on an event, the app creates a plain, unencrypted file containing the event name, the session date and the roster names, and opens your device's share sheet. You decide whether and to whom to send it; the app sends nothing itself and we do not receive it. A person who receives the file can send back a file of the marks they recorded, which you open and review before anything is added. If you open a handoff file from someone else, its event, roster names and your marks stay on your device (and in your own Google Drive backup if you have enabled it) until you remove the event.

### Exports and Backups (Plaintext ZIP and CSV)
- **Local backup:** exporting a backup creates a ZIP file containing your sessions, members, events and session history as **plain, unencrypted JSON**, and opens your device's share sheet. Anyone who gets the file can read it, so store and send it with care. Restoring reads the same format.
- **Reports:** exporting a report creates an unencrypted CSV file that you share through the share sheet.
- Exports and backups contain attendance data only. They do not contain your Google sign-in, the Apps Script URL, the Apps Script Sync Secret or the CISA sync token.

### Crash Diagnostics (Opt-In, Firebase Crashlytics)
The app uses **Firebase Crashlytics** (a Google service) for crash reporting, and it is **off unless you agree**. On first launch the app asks whether to send crash diagnostics; you can change your answer at any time in **Settings > Privacy > Crash Diagnostics**. Until you agree, collection is disabled and nothing is sent.

When it is on, Crashlytics receives crash and error reports: the error message and stack trace, the app version, device model and operating system version, a random Crashlytics installation identifier, and a few operational labels (such as which operation or screen failed). The app does not attach names, email addresses, roster records or tokens to these reports. Google processes this data as our service provider; see the [Firebase privacy information](https://firebase.google.com/support/privacy).

### What the App Does Not Collect
The app does not use advertising identifiers, analytics, tracking pixels or location. It does not download fonts or other assets at runtime. App lock uses your device's own biometric or passcode check; the app never sees your biometric data. Reminders are local notifications scheduled on your device.

## 2. Optional Integrations

Each of these is off until you set it up.

### Google Sign-In
Google Sign-In connects your Google account for Drive sync. The app requests your basic profile (email address and name) to show which account is connected.

### Google Drive Sync and Cloud Backups
If you turn on Drive sync:
- **Scope:** the app requests only the `drive.file` scope. With it, the app can see and change **only files and folders it created**; it cannot see or change any other file in your Google Drive.
- **What is stored:** the app creates a folder named **Attendance Tracker Data** in your Drive containing your attendance data as JSON files, and a **Backups** subfolder of ZIP snapshots. These files are **not encrypted by the app**. Google stores them in your Drive under your Google account's protections, and anyone you share the folder with can read them.
- **When it syncs:** when you sync manually and periodically in the background while sync is on.
- **Retention:** the app keeps every snapshot from the last 7 days, one per day up to 30 days, and always at least the 10 most recent; older snapshots are moved to your Drive trash, which Google empties after 30 days.

### Google Apps Script Webhook (Sheets Sync)
If you enter a Google Apps Script web app URL in Settings and run **Sheets & Drive Sync**, the app sends attendance records added since the last sync (date, event title, member name, status and whether they were late) to that URL over HTTPS. The script and the spreadsheet it writes to are yours; we never receive the data. The app only sends to `https://` URLs. If you set a **Sync Secret**, the app stores it in the device's secure storage and sends it with each sync request; the Apps Script boilerplate checks it against the `ATTENDANCE_SYNC_TOKEN` script property before changing the sheet. If you have an older deployment, copy the updated script, set that script property, and redeploy. Until you do, treat the URL like a password: anyone who has it can send data to your script.

### CISA Campus Work Tracker Sync
This optional cross-app sync is hidden behind a developer setting. If you enter a CISA Campus Work Tracker sync URL and token and choose to sync a session, the app sends that session to the URL over HTTPS: the event's id, name and schedule, the session date, and for each person their member id, name, attendance status, late flag and the time the mark was recorded. The token is sent with the request so the tracker can verify it. The app only sends to `https://` URLs, and the data goes only to the tracker you configured.

### Claude Connector (MCP Server)
The repository includes an optional connector (a remote Model Context Protocol server) that lets Claude read and record attendance in your data. If you deploy it, it runs as **your own Cloudflare Worker**, you sign in with Google, and only the one Google account you configure is allowed in. It uses the same `drive.file` scope and works on the same Drive files the app syncs; it can list events and people, read attendance and history, mark attendance, add people and change event rosters, but it cannot delete people, events or sessions. Your Google tokens are kept in an encrypted OAuth grant in your Cloudflare Workers KV; attendance data is not stored there. Data the connector returns is sent to the Claude client you connect it to and is handled under that service's terms. We do not operate the connector and do not receive any of this data.

## 3. How Credentials Are Stored
- **Google sign-in:** handled by Google Sign-In and your device's operating system; the app does not store your Google password.
- **CISA sync token:** stored in the device's secure storage (the iOS Keychain, kept on this device only, or Android Keystore-backed encrypted storage) rather than in plain app settings. If secure storage cannot be written, the app refuses to save the token, does not fall back to plain app settings, and tells you it could not be saved. A token saved in settings by an older version is moved into secure storage automatically the next time it is read and stays there only until that move succeeds. If Android's secure storage key stops working (which can happen after some device security changes), the app resets that storage and asks you to enter the token again. Clearing the token in Settings deletes it, and the app tells you if it could not.
- **Apps Script Sync Secret:** stored in the device's secure storage (the iOS Keychain, kept on this device only, or Android Keystore-backed encrypted storage) rather than in plain app settings, and never written to exports or local backups. If secure storage cannot be written, the app refuses to save it and tells you.
- **Apps Script URL and other settings:** stored in the app's settings on your device.
- **Device backups:** on both Android and iOS, the app opts out of automatic cloud and device-transfer backups, so its data and settings are not copied into those backups. Backups made before this version may still include app data, including the Apps Script URL and, in older backups, the CISA sync token in plain form. The Keychain copies of the token and Sync Secret are tied to this device and are not restored onto a different device.

## 4. Sharing and Sale of Personal Information
We **do not sell or share** personal information, as those terms are defined in the California Consumer Privacy Act (CCPA, as amended by the CPRA), and we do not use it for targeted advertising or profiling. Personal information leaves your device only:
- to your own Google account (Drive sync), Google Apps Script, CISA Campus Work Tracker or Claude connector, when you set them up;
- to people you choose to send a handoff file, backup or report to; and
- to Google (Firebase Crashlytics) as our service provider, only if you opt in to crash diagnostics.

## 5. Data Retention & Deletion
- **Local data:** stays on your device until you delete it. You can delete individual records in the app, or delete all app data by clearing the app's storage in your device settings or uninstalling the app. Records you delete in the app are kept locally as soft-delete tombstones for up to 90 days before automatic maintenance prunes them. On iOS, the Keychain can keep the CISA sync token and Apps Script Sync Secret after the app is uninstalled; the app deletes them the first time it is opened after being installed again. To remove them without reinstalling, clear the CISA token and Sync Secret in Settings before uninstalling.
- **Drive data:** turn off Drive sync or sign out in Settings, then delete the **Attendance Tracker Data** folder from your Google Drive and empty the trash. You can also remove the app's access in your Google Account's security settings.
- **Apps Script and CISA data:** stored in systems you control; delete it there.
- **Crash diagnostics:** turn off **Crash Diagnostics** in Settings to stop sending reports. Firebase Crashlytics keeps crash reports for 90 days. To ask us to delete reports sooner, contact us below.
- **Credentials:** clearing the CISA token or Apps Script Sync Secret in Settings deletes it from the device.

## 6. Security
Integrations send data over HTTPS only, and the app refuses non-HTTPS sync URLs. The app's own logs leave out names, email addresses and tokens. The CISA token and Apps Script Sync Secret are kept in the device's secure storage. Exports, backups and handoff files are not encrypted, so keep them somewhere safe.

## 7. Your Privacy Rights (including California)
Because your attendance data stays on your device and in accounts you control, you can access, correct, export and delete it yourself at any time using the app and your Google Drive. If you are a California resident, the CCPA gives you the right to:
- **know** what personal information we collect, use and disclose (this policy describes it);
- **delete** personal information we hold about you;
- **correct** inaccurate personal information;
- **opt out of the sale or sharing** of personal information (we do neither);
- **limit the use of sensitive personal information** (we do not use it to infer characteristics about you); and
- **not be discriminated against** for exercising these rights.

The only personal information we may hold about you is crash diagnostics you opted in to and any email you send us. To make a request, contact us below; we will verify the request by replying to the email address you write from and respond within 45 days.

**Do Not Track:** under the California Online Privacy Protection Act (CalOPPA), we disclose that the app does not track you across third-party websites or services, so it does not respond to Do Not Track signals differently; no tracking takes place either way.

**Children:** the app is not directed to children under 13, and we do not knowingly collect personal information from them.

## 8. Changes to This Policy
We may update our Privacy Policy from time to time. We will notify you of any changes by posting the new policy here and updating the "Effective Date" at the top of this page.

## 9. Contact Us
If you have any questions or concerns regarding this Privacy Policy, please contact us at:

**Email:** [yilongwang05@gmail.com](mailto:yilongwang05@gmail.com)
