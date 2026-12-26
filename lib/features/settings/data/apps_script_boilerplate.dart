/// Apps Script boilerplate copied from Settings. Its `doPost` requires the
/// shared secret in the `syncToken` field of the JSON body, compared against
/// the `ATTENDANCE_SYNC_TOKEN` script property, before any sheet rows are
/// changed.
const String appsScriptSyncBoilerplate =
    r'''const SYNC_TOKEN_PROPERTY = "ATTENDANCE_SYNC_TOKEN";

function doGet(e) {
  return ContentService.createTextOutput("The Attendance API is running successfully.");
}

function jsonResponse(payload) {
  return ContentService.createTextOutput(JSON.stringify(payload))
      .setMimeType(ContentService.MimeType.JSON);
}

function tokensMatch(provided, expected) {
  if (typeof provided !== "string" || provided.length !== expected.length) {
    return false;
  }
  let diff = 0;
  for (let i = 0; i < expected.length; i++) {
    diff |= provided.charCodeAt(i) ^ expected.charCodeAt(i);
  }
  return diff === 0;
}

function doPost(e) {
  try {
    const expectedToken = PropertiesService.getScriptProperties()
        .getProperty(SYNC_TOKEN_PROPERTY);
    if (!expectedToken) {
      return jsonResponse({
        status: "error",
        message: "Set the " + SYNC_TOKEN_PROPERTY + " Script Property before syncing."
      });
    }

    const data = JSON.parse(e.postData.contents);
    if (!tokensMatch(data.syncToken, expectedToken)) {
      return jsonResponse({ status: "error", message: "Unauthorized" });
    }

    const ss = SpreadsheetApp.getActiveSpreadsheet();
    let sheet = ss.getSheetByName("Raw Logs");
    
    // 1. Setup Sheet and Headers
    if (!sheet) {
      sheet = ss.insertSheet("Raw Logs");
    }
    
    // Lock in the 6-column header. Changed "Points" to "Attendance Value"
    sheet.getRange(1, 1, 1, 6).setValues([["Sync Time", "Meeting Date", "Event", "Member", "Is Present", "Attendance Value"]])
         .setFontWeight("bold").setBackground("#f3f3f3");
    sheet.setFrozenRows(1);

    const syncTime = data.date || new Date().toISOString(); 
    
    let newData = [];

    // 2. Process incoming app records (No merging, just mapping)
    data.records.forEach(record => {
      // If a record is explicitly marked as deleted in the app's DB, we just skip it
      const isDeleted = (record.status && record.status.toLowerCase() === 'deleted') || 
                        (record.action && record.action.toLowerCase() === 'delete');
      
      if (!isDeleted) {
        let meetingDate = record.date || "";
        let event = record.event || "";
        let member = record.member || "";

        // Extract clean names/dates if structured fields are missing
        if (!event || !member) {
          const rawName = record.name || "";
          const match = rawName.match(/^\[(.*?)\]\s*(.*?)\s+-\s+(.*)$/);
          if (match) {
            meetingDate = meetingDate || match[1].trim();
            event = event || match[2].trim();
            member = member || match[3].trim();
          } else {
            member = member || rawName;
          }
        }

        // Generate the boolean and the numeric value for the Pivot Table
        const isPresent = (record.status && record.status.toLowerCase() === 'present');
        const attendanceValue = isPresent ? 1 : 0; 
        
        // Push cleanly formatted row to our array
        newData.push([syncTime, meetingDate, event, member, isPresent, attendanceValue]);
      }
    });

    // 3. WIPE AND REPLACE
    // Clear all existing data (leaving the header untouched)
    if (sheet.getLastRow() > 1) {
      sheet.getRange(2, 1, sheet.getLastRow() - 1, 6).clearContent();
    }
    
    // Dump the fresh app database into the sheet
    if (newData.length > 0) {
      sheet.getRange(2, 1, newData.length, 6).setValues(newData);
    }

    return jsonResponse({
      status: "success", 
      totalRows: newData.length,
      message: "Sheet wiped and fully replaced."
    });

  } catch (error) {
    return jsonResponse({
      status: "error", 
      message: error.message
    });
  }
}''';
