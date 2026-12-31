---
layout: default
title: User Guide
---

# 📖 User Guide

## Introduction
The Attendance Tracker is designed to make event management and member engagement tracking effortless. It prioritizes privacy by keeping all your data in your personal Google account.

## Features

### 1. Hub Dashboard
The Hub is your home screen, providing a bird's-eye view of your organization.
- **Recent Sessions**: View and edit the most recent attendance logs.
- **Quick Actions**: Access member lists, settings, and new session creation.
- **Event Highlights**: See upcoming or recently missed recurring events.

### 2. Member Management
The Members tab is where you manage your roster.
- **Adding Members**: Type a name and add it. Everyone is kept in one alphabetical list.
- **Search & Filter**: Find members instantly as you type.
- **Duplicate Prevention**: The system warns you if a member with a similar name already exists.
- **Soft Delete**: Deleting a member preserves their historical records while removing them from the active list.

### 3. Attendance Taking
The core interaction of the app.
- **Event Selection**: Choose from existing events or create a "custom" session.
- **Name Grid**: Everyone on the roster appears as a tile in one alphabetical grid. Tap a name to mark them present, and use the letter strip at the side to jump to a letter.
- **Guest who is already a member**: If you marked someone as a guest and they turn out to be in your members, open the saved session, tap the three dots on their row and choose **Match to a member**. Their guest entry becomes the member's own attendance for that session, and **Undo** takes it back.
- **Real-time Stats**: View the percentage of present members as you go.

### 4. Handing Off a Session
Ask someone else to take attendance for one session, on their own phone. No accounts and no connection between the phones are needed.
- **Hand off**: Open an event's menu and choose **Hand off**. The app explains what the file holds, then opens your phone's share sheet. The file is plain and unencrypted and contains only the event name, the date and the roster names, so send it to someone you trust.
- **Helper**: They install the app and open the file (tap it, or use **Open handoff file** at the top of the Hub). The event appears on their Hub marked **Someone else's**. They mark names as usual; **Add someone** records a guest. When they tap **Done** they choose **Send back**, which shares a result file with you. Afterwards they can remove the event and everything it brought from their phone.
- **You**: Open the result file. You see who marked and how many were present first, and nothing changes until you tap **Add to session**. Present beats absent if you had already marked someone, and adding the same file twice changes nothing.

### 5. Google Drive Sync
Keep your data safe across multiple devices.
- **Automatic Sync**: Data is synced on app launch and whenever major changes occur.
- **Manual Backups**: Create timestamped snapshots from the Settings page.
- **Merge Engine**: No data is lost; edits from different devices are intelligently merged using a "last-write-wins" strategy.

### 6. Reporting and Export
Get your data into external tools for deeper analysis.
- **CSV Export**: Generate a standard comma-separated file for Excel or Numbers.
- **Google Sheets Sync**: Direct integration that pushes attendance records to a specified Google Sheet.

## Privacy & Security
- **No App Server**: Your data is stored on your device and, if you turn on sync, in a folder in your own Google Drive. Optional integrations (Apps Script, CISA tracker, Claude connector) send data only to destinations you set up, and crash reports go to Firebase Crashlytics only if you opt in. See the [Privacy Policy](./PRIVACY_POLICY.md).
- **Minimum Permissions**: The app only asks for the `drive.file` scope, meaning it can only see the files and folders it created in your Drive.
- **GDPR Ready**: Local control over data and easy export/deletion options.
