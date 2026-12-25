# How Singapore's Bus Network Feeds the MRT

**An analysis of weekday bus and MRT ridership using LTA DataMall data**
Python · PostgreSQL · Power BI · Tableau · K-means clustering

🔗 **Interactive map (Tableau Public):** [TABLEAU_LINK]
📊 **Power BI dashboard:** [`dashboards/powerbi/sg_transit.pbix`](dashboards/powerbi/) (screenshots below)

---

## The business problem

Peak-hour bus demand in Singapore is concentrated at bus–MRT interchanges, and **its direction depends on what the interchange is for**. Home-side interchanges take in riders in the morning and send them out in the evening. Workplace-side interchanges do the opposite.

If you plan bus capacity from total ridership alone, you miss **which direction and which time of day** each interchange is under pressure.

**Audience:** transport planners and bus operators.
**Decisions this supports:** where to add peak capacity and in which direction, where evening boarding queues are likely to form, and which interchanges should be planned together with their MRT station.

---

## Key findings

> Figures are weekday averages per day for November 2026, unless stated.

**1. Weekday demand has two sharp peaks; weekends do not.**
On weekdays, bus tap-ins peak at about 0.39M per hour at 7am and again at 6pm. Weekend ridership is spread more evenly across the day.

**2. Demand is concentrated.**
[X]% of bus stops handle half of all bus tap-ins. The busiest stops are all interchanges, led by Boon Lay and Woodlands (each over 2.2M weekday taps a month), then Tampines, Toa Payoh and Yishun. *(Q7, clustering sense-check)*

**3. Bus stops fall into four clear behaviour types.**
K-means clustering on each stop's 24-hour pattern (4,406 stops with enough riders) found:

| Type | Stops | Pattern |
|---|---|---|
| Residential: morning departures | 1,407 | Tap-ins spike at 7am as people leave home |
| School/industrial: 8am arrivals | 499 | A very sharp tap-out spike at 8am |
| MRT interchange/office: evening departures | 581 | Tap-outs in the morning, a large tap-in spike at 6pm |
| Mixed / all-day use | 1,919 | Fairly even through the day |

**4. Interchanges work as MRT feeders, and the flow reverses between the morning and evening peaks.** *(Q10)*

| Stop type | AM peak: tap-outs ÷ tap-ins | PM peak: tap-ins ÷ tap-outs |
|---|---|---|
| Bus interchange/terminal | **1.35** | **1.62** |
| MRT/LRT station stop | **1.53** | 1.04 |
| Other stops | 0.82 | 0.88 |

At interchanges and MRT station stops, more riders get **off** buses in the morning (to take the MRT) and **on** buses in the evening (to go home). Ordinary stops show the reverse pattern.

Hour by hour, bus tap-outs at interchanges move closely with MRT tap-ins at the station next door (correlation 0.85–0.97 at five of six interchanges tested). *(Q12)*

**5. Not every interchange is a home-side feeder.** *(Q11)*
11 of the 20 busiest interchanges and station stops fit the feeder pattern. **Joo Koon** shows the opposite: riders arrive by MRT in the morning and board buses out to the Tuas industrial area. Yio Chu Kang shows a similar workplace-side pattern. Some interchanges, such as Clementi and Yishun, are mixed: they fit the evening pattern but not the morning one.

---

## Recommendations

These are directions for further investigation, not final decisions. The data shows demand only, not bus capacity (see Limitations).

1. **Plan home-side interchanges around the evening peak.** At interchanges such as Tampines, Choa Chu Kang and Punggol, evening boarding exceeds alighting by 1.5–1.8×, so evening departures and boarding-berth space are the likely pressure points.
2. **Treat workplace-side interchanges (e.g. Joo Koon) as a separate group**, with outbound morning capacity as the priority.
3. **Plan each interchange together with its MRT station and nearby station stops.** The feeder role can be split across several stop codes (e.g. Yishun Int and Yishun Stn Exit E), so looking at one stop alone underestimates the hub.

---

## Dashboards

**Power BI: network overview, peak hotspots, stop types, interchanges**

![Overview](docs/charts/pbi_1_overview.png)
![Hotspots](docs/charts/pbi_2_hotspots.png)
![Stop types](docs/charts/pbi_3_stop_types.png)
![Interchanges](docs/charts/pbi_4_interchanges.png)

**Clustering: daily pattern for each stop type**

![Cluster profiles](docs/charts/cluster_profiles.png)

---

## How it was built

```mermaid
flowchart LR
    A[LTA DataMall API] -->|Python: fetch_lta_data.py| B[Raw CSVs]
    B -->|Python: load_to_postgres.py<br/>clean + validate| C[(PostgreSQL<br/>star schema)]
    C -->|SQL analysis<br/>02 + 05| D[Findings]
    C -->|Jupyter: K-means| E[stop_cluster table]
    E --> C
    C -->|SQL views| F[Power BI]
    C -->|export_for_tableau.py| G[Tableau Public]
```

| Step | Tool | File |
|---|---|---|
| Extract | Python (`requests`) | `scripts/fetch_lta_data.py` |
| Clean and load | Python (`pandas`, PostgreSQL `COPY`) | `scripts/load_to_postgres.py` |
| Data model | PostgreSQL star schema | `sql/01_schema.sql` |
| Analysis | SQL: CTEs, window functions (`RANK`, `LAG`, running totals), `FILTER`, `CORR` | `sql/02_analysis.sql`, `sql/05_interchange_analysis.sql` |
| Machine learning | scikit-learn K-means | `notebooks/03_cluster_bus_stops.ipynb` |
| BI layer | SQL views, Power BI with DAX measures | `sql/04_powerbi_views.sql`, `dashboards/powerbi/` |
| Maps | Tableau Public | `scripts/export_for_tableau.py`, `dashboards/tableau/` |

**Data:** [LTA DataMall](https://datamall.lta.gov.sg): Passenger Volume by Bus Stops, Passenger Volume by Train Stations, Bus Stops and Bus Routes. Three months were loaded (Sep–Nov 2026): 610,150 bus volume rows, 22,133 train volume rows, 5,212 bus stops and 26,950 route records.

**Choosing the number of clusters:** K = 2 gave the highest silhouette score (0.38) but only two very broad groups. K = 4 had the best score among the remaining options (0.22), sat at the bend of the elbow chart, and produced groups that could each be explained from their hourly pattern.

---

## Data quality and limitations

- **Monthly totals, not daily figures.** LTA gives monthly totals for each hour. These were divided by the number of weekdays or weekend days in the month, so weekday and weekend can be compared fairly. Public holidays are counted as weekdays in this step, which slightly understates weekday averages in months that contain one.
- **Month-over-month changes must be compared per day.** Raw totals made October look 12% busier than September, only because October has one more weekend day. Per day, the change was −0.35%.
- **6 stops** in the ridership data are missing from the current bus stop list (likely closed stops) and are excluded from the maps. 29 duplicate or invalid rows were removed during loading.
- **Tap data shows where a bus trip starts and ends, not the full journey.** Bus-to-bus transfers at interchanges add to tap-ins and tap-outs equally, which makes the feeder pattern look weaker than it really is.
- **The correlation in Finding 4 is supporting evidence only.** Most stops and stations peak at rush hour, so their hourly patterns move together to some degree anyway. The stronger evidence is the direction of flow reversing between the morning and evening peaks.
- **Stop types are assigned from stop names** ("Int", "Ter", "Stn"), which may misclassify a few stops.
- **Demand only.** The project measures how many people use each stop, not how many buses serve it, so it cannot yet measure crowding.

---

## Next steps

- **Add the supply side.** Combine Bus Services peak frequencies with Bus Routes to estimate **riders per bus at each stop**. This would turn "high demand" into a real measure of crowding.
- Group stops near the same transport hub into a single **node**, so each interchange is measured as one place.
- Add URA planning areas for analysis at the town level.
- Collect data over more months to see seasonal patterns (school holidays, year-end).

---

## Reproducing this project

1. Get a free API key from [LTA DataMall](https://datamall.lta.gov.sg/content/datamall/en/request-for-api.html).
2. Install Python 3.12+ and PostgreSQL, then create a database called `sg_transit`.
3. Create a `.env` file in the project root:
   ```
   LTA_API_KEY=your_key
   DB_USER=postgres
   DB_PASSWORD=your_password
   DB_HOST=localhost
   DB_PORT=5432
   DB_NAME=sg_transit
   ```
4. Run:
   ```
   pip install -r requirements.txt
   python scripts/fetch_lta_data.py
   python scripts/load_to_postgres.py
   ```
5. Run `notebooks/03_cluster_bus_stops.ipynb`, then `sql/04_powerbi_views.sql` in pgAdmin.
6. Run `python scripts/export_for_tableau.py` for the Tableau files.

LTA keeps only the last ~3 months of passenger volume data, so rerun `fetch_lta_data.py` monthly to build a longer history.

---

**Author:** Kim · Business Analytics, SUSS · [LinkedIn](LINKEDIN_LINK)

Data © Land Transport Authority, used under the [Singapore Open Data Licence](https://data.gov.sg/open-data-licence).
