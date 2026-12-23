# Sam's Monday Desk

**TL;DR:** One screen that tells CrunchCo's warehouse manager what to do first on a Monday morning in December. It runs on InterSystems Supply Chain Orchestrator (SCO): it loads the Holiday Rush data into the SCO data model and turns it into a ranked to-do list. The list says which supplier to call about which part, which late store orders can ship today, which lots to pick, and when damp air is coming. It covers all four contest tasks: supplier on-time KPI, next-expiring lot API, humidity alerts that raise SCO issues, and a one-screen warehouse dashboard. Start it with `docker compose up -d --build` and open http://localhost:52773 (login `superuser` / `SYS`).

![Sam's Monday Desk](docs/dashboard-top.jpg)

Demo video (2 minutes): https://youtu.be/v6ffq-AqaNQ

Live demo: https://monday-desk.developer.iris-cloud.app/monday/index.html (user `judge`, password `Baskets-2026`)



## Why Sam would use it on Monday

The dashboard opens with **Your Monday list**, built from the data rather than from fixed rules. With the contest snapshot it says:

1. **Call Cocoa Ridge Chocolatiers about Candy Canes.** Stores are waiting for baskets that need 293 candy canes, but only 70 good units are on the shelf. 1,001 units are on the road, 6 days past their ETA. This blocks the Peppermint Lovers, Gingerbread House Kit and Winter Wonderland baskets.
2. **Call Harvest Hollow Nut Co. about Gingerbread Cookies.** The shortfall is 31 units, and the shipment is 5 days past its ETA.
3. **Pack and ship 95 of 141 late store orders today.** Good stock covers every basket on these orders, oldest order first. The other 46 are waiting for candy canes.
4. **Damp air coming: protect cookies and candy.** This comes from the humidity forecast, and an SCO issue has been raised for it.
5. **Pull 10 expired lots off the shelf**, and 6. **65,333 units expire before they could reach a store.**
7. **North Pole Confections is only 56% on time.** Raise it at the next supplier review.

The dashboard also has the KPI tiles, a supplier scorecard, the parts that hold baskets back (with every inbound shipment for each), late orders split into "can ship today" and "waiting for stock", a "pack first" list, the humidity chart with open SCO issues, and revenue by basket.

The key step is that Monday Desk explodes every open store order into its parts through the SCO **BOM**. It allocates only *shippable* stock (not expired, not expiring within 21 days), oldest order first. This is how it knows that the real problem is candy canes, and not "late orders" in general.

## Try it in 3 steps

1. Start Docker, then run `sh start.sh` (macOS/Linux) or double-click `start.cmd` (Windows). It builds SCO with the Monday Desk, waits until it answers and opens http://localhost:52773.
2. Sign in with `superuser` / `SYS`. Read **Your Monday list** from the top: call about candy canes, ship 95 late orders, protect the cookies from the damp.
3. Pick **Gingerbread Cookies** under **Next lot to pick**. You get lot `LOT-7C6C1FEC`, with the expired lot and the four lots expiring within 21 days listed as skipped. Then click **Mark handled** on an open issue and see it closed in SCO.

## How to run

Requirements: Docker with Compose v2, git, and internet access during the build (to pull the SCO image and the contest dataset). There are no `sudo` steps.

```bash
git clone https://github.com/mohitb30/monday-desk.git
cd monday-desk
docker compose up -d --build
```

The first build takes about 3 minutes (most of it is pulling the SCO image). When it's done:

| What | Where |
|---|---|
| Dashboard | http://localhost:52773 (redirects to `/monday/index.html`), login `superuser` / `SYS` |
| Monday Desk API | http://localhost:52773/api/monday/brief |
| SCO KPI API | http://localhost:52773/api/SC/scbi/v1/kpi/values/MondayDesk_SupplierOnTime |
| Management Portal | http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC |

Stop it with `docker compose down`.


Everything is set up while the image builds (`iris.script` → `MondayDesk.Setup.Run()`): the dataset is loaded, the cubes are built, the KPIs are registered, the web apps are created and the humidity feed is added to the SCO production. A fresh clone in a fresh container gives the same result every time.

**Dataset:** the Dockerfile downloads the 17 CSVs from the organizers' repo (`isc-chlangle/sc-developer-contest-setup`) at a pinned commit. Any CSV you put into `dataset/` first is used instead.

**"Today":** the snapshot was taken on Friday 11 Dec 2026, so the desk opens on **Monday 14 Dec 2026, 08:00**. Use the date picker in the header (or `POST /api/monday/asof`) to look at another Monday. Click **Today** to follow the real clock. Expiry buckets, late orders and overdue shipments are recalculated for the date you choose.

## The four contest tasks

| Task | How Monday Desk does it | SCO features |
|---|---|---|
| 1. Supplier Performance KPI | Cube `MondayDeskSupplierDelivery` on SCO `SupplyShipment`, with the outcome (on time / late / overdue in transit / will be late), supplier, carrier and committed-date dimensions, and a days-late measure. The SCO KPI **`MondayDesk_SupplierOnTime`** (percentage: on time ÷ delivered, broken down by supplier) and **`MondayDesk_OverdueInbound`**. The dashboard shows a scorecard by supplier. When late trucks hold back a part that store orders are waiting for, Monday Desk raises one **SCO issue per short part** (category `Supplier delay`), updates it every hour and closes it (`noLongerValid`) when the part is no longer short. | Analytics Cube, Business KPI (registered through the SCO KPI API implementation, served by `/api/SC/scbi/v1/kpi/values/...`), Issue Management |
| 2. Next-Expiring Lot API | `GET /api/monday/nextlot/{item}` takes an item id (`PART004`) or part of a name (`gingerbread`). It returns the in-stock lot that expires next, skipping expired lots and lots that expire within 21 days, and lists the skipped lots with the reason. Optional `?asOf=` and `?minDays=`. | SCO inventory data (`ProductInventory`), IRIS REST API |
| 3. Humidity Alerts | The business service **`MondayDesk Humidity Feed`** runs inside the SCO production (`SC.Core.BP.SCDefaultProduction`) every hour. It fetches the hourly humidity forecast for the warehouse coordinates stored in the SCO `Location` record from Open-Meteo (free, no API key), stores it, and raises one **SCO issue** (`SC.Data.Issue`, category `Weather`) per damp spell (≥ 80% RH in the next 48 h). The issue lists the humidity-sensitive stock (cookies, candy, popcorn) and is updated, not duplicated, on the next run. KPI **`MondayDesk_DampHours`**. Sam can close the issue from the dashboard ("Mark handled"). | Data integration (Interoperability business service), Business KPI, Issue Management |
| 4. Warehouse Dashboard | One page at `/monday` with KPI tiles colored by the thresholds stored in each SCO KPI definition (% inventory that can no longer ship, late store orders, supplier on-time, overdue inbound, damp hours, revenue by basket), plus everything listed above. | Analytics Cubes, Business KPIs, dashboard |

If the weather service can't be reached (offline, firewall), the feed uses a clearly labeled **sample storm forecast**, so the alert flow can still be shown. The dashboard says which source it is showing.

## API

All endpoints use basic auth (`superuser` / `SYS` in the container).

| Method | Path | What it does |
|---|---|---|
| GET | `/api/monday/brief` | Everything on the dashboard as JSON: KPIs, Monday list, suppliers, bottlenecks, baskets, late orders, stock, humidity, issues |
| GET | `/api/monday/nextlot/{item}` | Next lot to pick (task 2) |
| GET | `/api/monday/kpis` | Values of the six Monday Desk KPIs, read from the SCO KPI framework |
| POST | `/api/monday/humidity/refresh` | Fetches the forecast now (`?mode=sample` for the demo storm) |
| POST | `/api/monday/issues/{id}/close` | Closes an SCO issue, with an optional `{"note": "..."}` |
| GET/POST | `/api/monday/asof` | Reads or changes the as-of date (`{"asOf": "2026-12-21"}`, `"live"` or `"default"`) |

```bash
curl -u superuser:SYS http://localhost:52773/api/monday/nextlot/PART004
# {"item": "PART004", "name": "Gingerbread Cookies (10 ct)", "nextLot": {"lot": "LOT-7C6C1FEC", "quantity": 93.0,
#  "expires": "2027-01-04 16:46:00", "daysLeft": 21.4}, "skipped": [{"lot": "LOT-DFED08D5", "reason": "expired"}, ...]}
```

## How it is built

```
src/MondayDesk/
  Loader.cls              CSV -> SCO data model (SC.Data.*), Embedded Python
  Config.cls              as-of date, 21-day ship window, humidity threshold, date rules shared by cubes and API
  Cube/*.cls              5 cubes: SupplierDelivery, LotExpiry, StoreOrders, Revenue, Humidity
  Setup.cls               installer + the 6 SCO KPI definitions
  Desk.cls                the Monday list, BOM explosion and stock allocation, next-lot logic (Embedded Python)
  Humidity/Feed.cls       Open-Meteo fetch, damp-spell detection, SCO issue upsert (Embedded Python)
  Humidity/Service.cls    hourly business service in the SCO production (weather + supplier watch)
  Humidity/Reading.cls    stored forecast
  REST.cls                /api/monday
web/index.html            the dashboard (plain HTML + JS, no build step)
Dockerfile, iris.script   build-time install on the SCO Community Edition image 2026.1-1.7.3
docker-compose.yml        SCO + Web Gateway
start.sh, start.cmd       one-click start: build, wait, open the dashboard
```

Rules worth knowing:
- **On time** means the delivery date is on or before the supplier's *committed* delivery date.
- **Too close to ship** means the lot expires before the as-of moment + 21 days, compared to the minute (a lot that expires 21.4 days out can ship).
- **Late store order** means an open or partially shipped order whose committed ship date is before the as-of day.
- The **Monday list** is ranked as follows: parts that block baskets stores are waiting for (largest shortfall first), then late orders that can ship now, then the humidity alert, then expired and soon-to-expire stock, then the worst supplier.

## Bonus Table

| Bonus Title | Proof | Added |
|---|---|---|
| Build Your Own Dataset | | |
| Business Intelligence Visualization | | |
| Embedded Python | `Loader.cls` (CSV load), `Desk.cls` (Monday list, BOM explosion, next-lot API), `Humidity/Feed.cls` (weather fetch, SCO issues) | + |
| Docker Container Usage | `Dockerfile`, `docker-compose.yml`, see "How to run" | + |
| IPM Package Deployment | | |
| Online Demo | Running on InterSystems Developer Cloud: https://monday-desk.developer.iris-cloud.app/monday/index.html (replace the prefilled user with `judge`, password `Baskets-2026`) | + |
| Implement an InterSystems Community Idea | | |
| Find a Bug in Supply Chain Orchestrator | Three reproducible bugs reported in sco-bug-reports: [#122](https://github.com/intersystems-community/sco-bug-reports/issues/122) (Numeric values silently rounded to two decimals), [#123](https://github.com/intersystems-community/sco-bug-reports/issues/123) (Data API search cannot find a value that contains a comma), [#124](https://github.com/intersystems-community/sco-bug-reports/issues/124) (a required attribute added to an object with records blocks PATCH) | + |
| Complete the Survey | Completed on 22 Dec 2026 ([contest survey](https://forms.cloud.microsoft/r/AGuRKF5Jpn)); the project link was entered in the form | + |
| First Article on Developer Community | | |
| Second Article on Developer Community | | |
| Video | 2-minute demo of Sam's Monday-morning routine in the running app: https://youtu.be/v6ffq-AqaNQ | + |

## Author

Mohit Babel. I designed and directed the project and made the product decisions. I used Claude (Anthropic) as an AI coding assistant to write and test the code.

## License

MIT
