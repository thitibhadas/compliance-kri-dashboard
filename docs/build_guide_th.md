# คู่มือสร้าง Compliance & KRI Dashboard ทีละขั้น

คู่มือนี้พาทำตั้งแต่ติดตั้งโปรแกรม สร้างฐานข้อมูล ไปจนถึงทำรายงาน Power BI ให้เสร็จและเอาขึ้น GitHub
เวลาโดยประมาณ: SQL ประมาณ 30 นาที, Power BI ประมาณ 4-6 ชั่วโมง (ครั้งแรก)

มี 2 ทางเลือก

| ทาง | เหมาะกับ | ข้ามขั้นไหนได้ |
|---|---|---|
| **A. SQL Server + Power BI** (แนะนำ) | อยากโชว์ทักษะ SQL ด้วย ตรงกับ JD ที่ขอ SQL | ไม่ข้าม |
| **B. CSV อย่างเดียว** | เครื่องลง SQL Server ไม่ได้ หรืออยากเริ่ม Power BI ก่อน | ข้ามขั้น 1-2 ใช้ไฟล์ใน `data/powerbi/` |

---

## ขั้น 0: สิ่งที่ต้องมี (ฟรีทั้งหมด)

- **Windows** (Power BI Desktop มีแค่บน Windows ถ้าใช้ Mac ต้องใช้ Parallels หรือ VM)
- **Power BI Desktop** จาก Microsoft Store
- **SQL Server 2022 Developer** หรือ Express (ทาง A) + **SSMS** (SQL Server Management Studio)
- **Python 3.9+** (ไม่บังคับ ใช้เฉพาะถ้าอยากสร้างข้อมูลใหม่)

---

## ขั้น 1: สร้างฐานข้อมูล (ทาง A)

1. ก๊อปโฟลเดอร์ `data/raw` ไปไว้ที่ `C:\ComplianceKRI\data\raw\`
   (SQL Server ต้องอ่านโฟลเดอร์นี้ได้ ถ้าเจอ error "Access is denied" ให้คลิกขวาโฟลเดอร์ > Properties > Security
   แล้วเพิ่มสิทธิ์ Read ให้ `NT Service\MSSQLSERVER` หรือ `NT Service\MSSQL$SQLEXPRESS`)
2. เลือกวิธีรันอย่างใดอย่างหนึ่ง

   **วิธีที่ 1: คำสั่งเดียว** เปิด Command Prompt ที่โฟลเดอร์ `sql`
   ```
   sqlcmd -S localhost -E -I -i run_all.sql -v DataPath="C:\ComplianceKRI\data\raw"
   ```
   (ถ้าใช้ Express ให้เปลี่ยน `localhost` เป็น `localhost\SQLEXPRESS`)

   **วิธีที่ 2: ทีละไฟล์ใน SSMS** (ดีสำหรับเรียนรู้) เปิดแล้วกด Execute ตามลำดับ
   `00` > `01` > `02` > `03` > `03b` (แก้ path ก่อน) > `04` > `05` > `07`

3. ผลลัพธ์ที่ต้องได้
   - `04` แสดง `snapshot_rows_written = 2392`
   - `07` แสดง **PASS ทั้ง 14 แถว**
4. ลองรัน `06_analysis_queries.sql` ดูทีละ query อ่าน comment แต่ละข้อ เพราะเป็นคำถามที่เอาไปเล่าตอนสัมภาษณ์ได้

> **ทำไมต้องมี KRI snapshot?** KRI คำนวณครั้งเดียวใน SQL ทุกสิ้นเดือน แล้วเก็บ threshold ไว้ด้วย
> ถ้าวันหลังธนาคารเปลี่ยน risk appetite ตัวเลขที่เคยรายงานคณะกรรมการไปแล้วจะไม่เปลี่ยนตาม
> ซึ่งเป็นสิ่งที่ auditor และ ธปท. คาดหวัง

---

## ขั้น 2: ดึงข้อมูลเข้า Power BI

**ทาง A (SQL Server)**
1. Power BI Desktop > Home > **Get data** > **SQL Server**
2. Server: `localhost`, Database: `ComplianceKRI`, Data connectivity mode: **Import**
3. ในหน้า Navigator ติ๊กเฉพาะ 13 view ใน schema `rpt` (DimDate ... FactKRISnapshot)
   **ไม่ต้อง** เลือก `vw_kri_scorecard_bankwide` และไม่เลือกตารางใน `dim` / `fact`
4. กด **Transform Data** แล้วเปลี่ยนชื่อตารางให้ตัด `rpt ` ข้างหน้าออก เช่น `rpt DimDate` > `DimDate`
   (ชื่อตารางต้องตรงกับใน `measures.dax`)
5. Close & Apply

**ทาง B (CSV)**
1. Get data > **Text/CSV** > เลือกไฟล์ใน `data/powerbi/` ทีละไฟล์ (13 ไฟล์) หรือใช้ Get data > Folder แล้ว Combine ไม่แนะนำเพราะแต่ละไฟล์ต่างโครงสร้าง
2. ใน Power Query ตรวจ data type: คอลัมน์ `*_date` = Date, `year_month` / `year_month_th` = Text, key และ flag = Whole number
3. File origin ให้เลือก **65001: Unicode (UTF-8)** ไม่งั้นชื่อเดือนภาษาไทยจะเพี้ยน

---

## ขั้น 3: สร้าง Model

เปิด **Model view** (ไอคอนที่ 3 แถบซ้าย)

1. **ลบ relationship ที่ Power BI สร้างให้อัตโนมัติ** ทั้งหมดก่อน (มักสร้างผิด) แล้วสร้างใหม่ตามตารางใน `powerbi/model.md`
   วิธีสร้าง: ลากคอลัมน์จาก Dim ไปวางบนคอลัมน์ใน Fact
2. relationship ที่ต้องเป็น **Inactive** (เส้นประ): ดับเบิลคลิกเส้น > เอาติ๊ก "Make this relationship active" ออก
   - `DimDate[date]` > `FactAMLAlert[closed_date]` และ `[str_filed_date]`
   - `DimDate[date]` > `FactPolicyBreach[resolved_date]`
   - `DimDate[date]` > `FactAuditFinding[closed_date]`
3. **ห้าม** เชื่อม `DimEmployee[bu_key]` หรือ `DimCustomer[home_bu_key]` กับ `DimBusinessUnit` (จะเกิด ambiguous path)
4. **Mark as date table**: คลิกตาราง `DimDate` > Table tools > Mark as date table > เลือกคอลัมน์ `date`
   (สำคัญมาก ถ้าไม่ทำ MoM / 3M average / training completion จะผิด)
5. Sort by column (Data view > เลือกคอลัมน์ > Column tools > Sort by column)
   - `DimDate[year_month_th]` sort by `year_month_sort`
   - `DimDate[month_name]` sort by `month_number`
   - `DimKRI[kri_label]` และ `DimKRI[kri_code]` sort by `display_order`
6. ซ่อนคอลัมน์ `*_key` ทุกตัว (คลิกขวา > Hide in report view)

---

## ขั้น 4: ใส่ DAX measures ทีเดียว 72 ตัว

1. Home > **Enter data** > ตั้งชื่อตาราง `_Measures` > Load (ตารางเปล่าไว้เก็บ measure)
2. เปิด **DAX query view** (ไอคอนที่ 4 แถบซ้าย)
3. เปิดไฟล์ `powerbi/measures.dax` ก๊อปทั้งไฟล์ไปวาง
4. กดปุ่ม **Update model with changes** ด้านบน > measure ทั้งหมดจะถูกเพิ่มเข้า `_Measures`
5. กด **Run** เพื่อรัน `EVALUATE` ท้ายไฟล์ ควรได้ค่าของ ส.ค. 2026 ตรงกับ `docs/expected_values.md`
   (AML-01 = 0.1765 Red, AML-02 = 34.37 Red, AML-03 = 0.71 Red ...)
6. กลับไป Model view ลบคอลัมน์ `Column1` ใน `_Measures` (ตารางจะกลายเป็นไอคอนเครื่องคิดเลข อยู่บนสุด)
7. ตั้ง Display folder และ Format ตามตารางใน `model.md`
   - เลือกหลาย measure พร้อมกันได้ใน Model view (Ctrl+คลิก) แล้วพิมพ์ Display folder ทีเดียว
   - **KRI Value** ใช้ *Dynamic format string*: Measure tools > Format > Dynamic แล้ววาง
     ```
     SWITCH ( SELECTEDVALUE ( DimKRI[unit] ), "%", "0.0%", "days", "0.0", "0.00" )
     ```

> ถ้าเวอร์ชัน Power BI ของคุณไม่มี DAX query view ให้สร้างทีละตัว: คลิกขวา `_Measures` > New measure
> แล้วก๊อปแต่ละก้อน (ส่วนหลัง `MEASURE '_Measures'[...] =`)

---

## ขั้น 5: ใส่ Theme และโครงหน้า

1. View > Themes > **Browse for themes** > เลือก `powerbi/kri_theme.json`
2. View > Page view > ตั้ง canvas 16:9 (1280 x 720)
3. สร้าง 6 หน้า: `KRI Overview`, `AML Monitoring`, `Policy Breaches`, `Audit Findings`, `Training`, `KRI Detail`
4. ทำ header + slicer ที่หน้าแรกให้เสร็จก่อน แล้ว **Copy ไปวางทุกหน้า** (Power BI จะถามว่าจะ sync slicer ไหม ตอบ Sync)
5. ใส่ page filter `DimDate[is_data_period] = 1` ทุกหน้า

ตำแหน่งและฟิลด์ของทุก visual อยู่ใน `powerbi/page_layout.md` ทำตามทีละแถวได้เลย

---

## ขั้น 6: Conditional formatting แบบ RAG (หัวใจของ dashboard)

**Heat-map (Matrix)**
1. วาง Matrix: Rows = `DimKRI[kri_code]`, Columns = `DimDate[year_month_th]`, Values = `[KRI Value]`
2. Format > Cell elements > **Background color** = On > กดปุ่ม fx
3. Format style = **Field value**, What field should we base this on = `[KRI RAG Colour]`
4. ทำซ้ำกับ **Font color** ใช้ `[KRI RAG Font Colour]`
5. ปิด Row/Column subtotals

**จุดสี RAG ในตาราง scorecard**
- ใส่ `[KRI RAG Dot]` เป็นคอลัมน์ > Cell elements > **Font color** > Field value = `[KRI RAG Colour]`
- ทำแบบเดียวกันกับ `[KRI Trend Arrow]` ใช้ `[KRI Trend Colour]` (ลูกศรขึ้นอาจเป็นสีเขียวได้ ถ้า KRI นั้น "สูงยิ่งดี")

---

## ขั้น 7: Drill-through และ Tooltip

1. หน้า `KRI Detail`: ลาก `DimKRI[kri_code]` ไปที่ช่อง **Drill through** ใน Visualizations pane
2. Power BI จะใส่ปุ่ม Back ให้อัตโนมัติ
3. ที่หน้าแรก คลิกขวาที่ KRI ในตาราง > Drill through > KRI Detail ต้องเห็นกราฟ trend พร้อมเส้น threshold
4. คลิกขวาที่แท็บหน้า KRI Detail > **Hide page** (ให้เข้าได้ทาง drill-through เท่านั้น)

---

## ขั้น 8: ตรวจตัวเลข (อย่าข้าม)

เปิด `docs/expected_values.md` แล้วเทียบ

- เลือก Month = **ส.ค. 69** ตาราง scorecard ต้องได้ AML-01 = 17.6% Red, AML-02 = 34.4 days Red, AML-03 = 71.0% Red
- เลือก Month = **พ.ย. 69** การ์ด Open Alerts ในหน้า AML ต้องได้ 308

ถ้าไม่ตรง สาเหตุที่พบบ่อย
1. ไม่ได้ Mark as date table
2. relationship inactive หาย หรือผูกผิดคอลัมน์
3. คอลัมน์ flag ถูก import เป็น True/False (ต้องเป็นตัวเลข 0/1)
4. ชื่อตารางยังมี `rpt ` นำหน้า

---

## ขั้น 9: เอาขึ้น GitHub และทำให้คนดูเข้าใจใน 30 วินาที

1. ถ่าย screenshot ทุกหน้า (ขนาด 1280 x 720) เก็บใน `docs/images/` แล้วใส่ใน README ตรงที่มี comment ไว้
2. อัดวิดีโอสั้นหรือ GIF 30-60 วินาที: เปลี่ยนเดือนจาก พ.ค. ไป ส.ค. 69 ให้เห็น AML เปลี่ยนเป็นแดง แล้ว drill-through
3. บันทึก `.pbix` ไว้ในโฟลเดอร์ `powerbi/` (ไฟล์ประมาณ 2-5 MB ใส่ GitHub ได้)
4. สร้าง repository ชื่อเช่น `compliance-kri-dashboard` แล้ว push ทั้งโฟลเดอร์
5. ถ้าอยากให้คลิกดูได้เลย ใช้ **Publish to web** ใน Power BI Service ได้ เพราะข้อมูลเป็นข้อมูลสมมติ
   (ห้ามทำกับข้อมูลจริงของบริษัท เพราะลิงก์เป็น public)
6. ใส่ลิงก์ GitHub ใน CV ส่วน Projects และ LinkedIn Featured

---

## ขั้น 10: เตรียมเล่าตอนสัมภาษณ์

**เล่าแบบ 1 นาที (STAR)**
> ผมทำ dashboard ติดตาม KRI ด้าน compliance ของธนาคารสมมติ 8 ตัว ครอบคลุม AML, policy breach, audit finding
> และ mandatory training ออกแบบ star schema ใน SQL Server เขียน stored procedure คำนวณ KRI ทุกสิ้นเดือนเก็บเป็น snapshot
> พร้อม threshold แล้วทำรายงาน Power BI 6 หน้าที่มี RAG heat-map และ drill-through
> ในข้อมูลมีเหตุการณ์ที่ dashboard จับได้ เช่น ช่วงที่เปิด scenario บัญชีม้า alert เพิ่มราว 1 ใน 3 ทำให้ backlog เกิน SLA
> และ STR ส่งช้าเป็นสีแดง 4 เดือน จนเพิ่มคน 8 คนและ tune scenario แล้วกลับมาเขียว

**คำถามที่น่าจะโดนถาม และประเด็นตอบ**

| คำถาม | ประเด็นตอบ |
|---|---|
| ทำไมเก็บ numerator / denominator แทน % | รวมระดับ division / ทั้งธนาคารได้ถูก (ratio of sums) ถ้าเฉลี่ย % ของแต่ละสาขา หน่วยเล็กจะมีน้ำหนักเท่าหน่วยใหญ่ |
| "Open as of" คำนวณยังไง | `created <= d AND (closed IS NULL OR closed > d)` ทำให้ย้อนดู backlog ณ สิ้นเดือนใดก็ได้ ทั้งใน SQL และ DAX |
| ทำไม KRI-AUD-02 ใช้ original due date | กันไม่ให้การขอเลื่อน due date ซ้ำๆ ซ่อนปัญหาการแก้ไขที่ช้า |
| threshold มาจากไหน | เป็น risk appetite ที่ตั้งเอง (illustrative) ของจริงจะมาจาก Risk Appetite Statement ที่บอร์ดอนุมัติ และทบทวนปีละครั้ง |
| ตรวจคุณภาพข้อมูลยังไง | มี 14 checks ใน `07_data_quality_checks.sql` เช่น วันที่ปิดก่อนวันเปิด, STR ที่ไม่ได้ escalate, reconcile snapshot กับการนับตรง |
| ถ้าทำจริงในองค์กรจะต่อยอดอะไร | incremental load, SQL Agent job, row-level security ตาม BU, เก็บประวัติ threshold แบบ SCD Type 2, แจ้งเตือนเมื่อ KRI เป็นแดง |
| ข้อมูลส่วนบุคคล | ใช้รหัสแทนชื่อ ตามหลัก data minimisation ของ PDPA ชั้นรายงานไม่จำเป็นต้องเห็นชื่อ |

**คำศัพท์ที่ควรพูดได้คล่อง**: KRI vs KPI, risk appetite / tolerance, RAG, STR / CTR (รายงานธุรกรรมเงินสด 2 ล้านบาทขึ้นไปต่อ ปปง.),
three lines of defence, star schema, fact grain, periodic snapshot, semi-additive measure, role-playing dimension

---

## ปรับแต่งข้อมูลเอง (ไม่บังคับ)

```bash
pip install -r requirements.txt
python generator/generate_data.py --seed 651       # seed เดิม = ข้อมูลเหมือนเดิมทุกครั้ง
python generator/generate_data.py --seed 2027      # seed ใหม่ = ข้อมูลชุดใหม่ (ตัวเลขใน expected_values จะเปลี่ยน)
```

แก้ threshold ได้ที่ `sql/02_reference_data.sql` แล้วรัน `02` และ `04` ใหม่ ส่วน SLA แก้ในตาราง `etl.config`
