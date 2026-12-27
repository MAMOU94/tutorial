# Database Read / Write Discussion

## Goal

Keep database tables editable in Data Explorer while making database write-back an explicit choice.

## Agreed behavior

- **Read only:** edits remain available in Data Explorer, but stay local and do not change the database.
- **Read / write:** supported edits to the loaded table are translated into SQL and applied automatically after a short pause. No separate Apply button is needed.
- Checked rows define which records remain in the database. Unchecking a row deletes it from the table while keeping its data in the local DEM dataset; checking it again restores it.
- Saving the current dataset as a new database table is a separate action and requires Read / write mode.
- Each table must have a primary key for safe live write-back. Views and tables truncated to the first 10,000 rows cannot use Read / write.
- A failed database write shows an error and returns the connection to Read only; the Data Explorer edits remain local.

## Using Read / write

1. Connect to the database.
2. Choose **Read / write** in the Database access block if you want the mode to remain enabled when the table loads.
3. Load the table into Data Explorer.
4. Edit the table. Supported changes are sent to the database automatically.

If the table is already loaded in Read only, reopen the Database panel and choose **Read / write**. If the option is disabled, the panel explains why, such as a missing primary key, a view, or truncated data.

## SQL write-back

The app issues SQL for supported changes:

- Cell edits: `UPDATE`
- Added rows: `INSERT`
- Deleted rows: `DELETE`
- Added or removed columns: database schema changes (`ALTER TABLE`)

The app does not display generated SQL in the panel. Database constraints or engine-specific schema rules can reject an operation.

## Database panel layout

The panel is organized as three compact blocks on desktop:

1. Connection parameters
2. Database access mode, Connect/Disconnect, and save-dataset controls
3. Table and view selection

At narrower window sizes, the blocks stack and the panel scrolls.

## Implementation status

The Read / write mode, SQL write-through, compact panel, and mode persistence on table load are implemented on the `mysql-integration` branch. The production renderer build passed. Live behavior still needs verification against the user’s database and driver.
