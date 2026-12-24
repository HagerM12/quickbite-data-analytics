# QuickBite Analytics | LogicByte Batch 011
**Author:** Hajer Mohammed Babiker | Project 02

Analysis period: January–June 2026.

## Project navigation
- 01_Raw_Data: original orders, customers, restaurants and riders CSVs.
- 02_Python: cleaning and exploratory analysis notebook, cleaned orders and audit summary.
- 03_SQL: MySQL schema, analysis script and historical query exports. The exports are evidence from previous execution, not a fresh database run.
- 04_Excel: final Excel analysis workbook and separate PivotTables workbook.
- 05_Visualizations: native Power BI dashboard and supporting notebook charts.
- 06_Report: integrated academic and business report.

## Reproduction
Run the Python notebook with the four original CSVs available at its configured paths. Review the audit and cleaned data. In MySQL 8, create the quickbite database using the schema script, import the cleaned orders and execute the analysis queries. Open the Excel workbook in Excel. Open the PBIX in Power BI Desktop; refresh requires access to the configured MySQL source (localhost:3306) and credentials.

## Reference KPIs
14,673 orders; 13,436 delivered; 1,237 cancelled; net revenue 8,328,312; 3,135 active customers; 43.27% late among 13,378 valid delivery records.

## Verification limitations
Native Excel PivotTables, fresh notebook execution, complete MySQL execution and Power BI Desktop refresh/DAX evaluation require final verification. Historical outputs are not proof of a fresh run. The QUICK50 comparison should use all other first-order customers, not only customers without a coupon. Associations do not establish causation.

## Data access
This private repository preserves the full academic submission. The raw customer dataset includes a name field, and third-party training data must not be redistributed publicly unless permission and data classification are confirmed. The public portfolio should only link permitted aggregate evidence.
