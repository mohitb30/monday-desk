/// Humidity feed for the CrunchCo warehouse.
/// <ol>
/// <li>Fetches the hourly relative-humidity forecast for the warehouse coordinates (taken from the SCO
///     Location record) from Open-Meteo (free, no API key).</li>
/// <li>Stores it in MondayDesk.Humidity.Reading (rebuilds the humidity cube that feeds the SCO KPI).</li>
/// <li>Finds damp spells (hours at or above the threshold) in the next 48 hours and raises one SCO issue
///     (SC.Data.Issue, category "Weather") per spell, listing the humidity-sensitive stock in the warehouse.</li>
/// </ol>
/// If the weather service cannot be reached (offline demo, firewall), it falls back to a clearly labelled
/// sample forecast with a winter storm, so the alert flow can still be seen.
/// Runs every hour from the MondayDesk.Humidity.Service business service in the SCO production.
Class MondayDesk.Humidity.Feed
{

/// Product categories / families that go stale or sticky in damp air
Parameter SENSITIVE = "Cookies,Candy,Popcorn";

/// Create the SSL config and add the hourly business service to the SCO production
ClassMethod Install() As %Status
{
	set sc = ..EnsureSSL()
	if $$$ISERR(sc) quit sc
	set sc = ..AddToProduction()
	if $$$ISERR(sc) quit sc
	// first fetch right away so the dashboard has data
	set result = ..Run()
	write result, !
	quit $$$OK
}

ClassMethod EnsureSSL() As %Status
{
	new $namespace
	set $namespace = "%SYS"
	if ##class(Security.SSLConfigs).Exists("MondayDesk") quit $$$OK
	set props("Description") = "Sam's Monday Desk weather feed"
	quit ##class(Security.SSLConfigs).Create("MondayDesk", .props)
}

/// Add MondayDesk.Humidity.Service to the running SCO production (SC.Core.BP.SCDefaultProduction)
ClassMethod AddToProduction() As %Status
{
	set sc = $$$OK
	try {
		set prodName = ##class(Ens.Director).GetActiveProductionName()
		if prodName = "" set prodName = "SC.Core.BP.SCDefaultProduction"
		set prod = ##class(Ens.Config.Production).%OpenId(prodName)
		if '$isobject(prod) { set sc = $$$ERROR($$$GeneralError, "Production not found: " _ prodName) quit }
		for i = 1:1:prod.Items.Count() {
			if prod.Items.GetAt(i).Name = "MondayDesk Humidity Feed" { set found = 1 }
		}
		if '$get(found) {
			set item = ##class(Ens.Config.Item).%New()
			set item.Name = "MondayDesk Humidity Feed"
			set item.ClassName = "MondayDesk.Humidity.Service"
			set item.Category = "MondayDesk"
			set item.Comment = "Hourly humidity forecast for the warehouse; raises SCO issues for damp spells"
			set item.PoolSize = 1
			set item.Enabled = 1
			set setting = ##class(Ens.Config.Setting).%New()
			set setting.Name = "CallInterval", setting.Value = 3600, setting.Target = "Adapter"
			do item.Settings.Insert(setting)
			do prod.Items.Insert(item)
			set sc = prod.%Save()
			if $$$ISERR(sc) quit
			set sc = prod.SaveToClass()
			if $$$ISERR(sc) quit
		}
		if ##class(Ens.Director).IsProductionRunning() {
			set sc = ##class(Ens.Director).UpdateProduction(10, 1)
		}
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Fetch, store, evaluate. Returns a JSON summary.
ClassMethod Run(mode As %String = "") As %String
{
	if mode = "" set mode = $get(^MondayDesk("humidityMode"), "live")
	set loc = ..WarehouseCoordinates()
	// one run at a time (dashboard button and the hourly service may overlap)
	lock +^MondayDesk("humidityRun"):30
	if '$test quit {"error": "another humidity run is in progress"}.%ToJSON()
	try {
		set json = ..RunPy(mode, $listget(loc, 1), $listget(loc, 2), ##class(MondayDesk.Config).#WAREHOUSE, ##class(MondayDesk.Config).HumidityThreshold())
	} catch ex {
		set json = {"error": (ex.DisplayString())}.%ToJSON()
	}
	lock -^MondayDesk("humidityRun")
	// keep the humidity cube (and the KPI on top of it) current
	do ##class(%DeepSee.Utils).%BuildCube("MondayDeskHumidity", 0, 0)
	quit json
}

ClassMethod WarehouseCoordinates() As %List
{
	set id = ##class(MondayDesk.Config).#WAREHOUSE
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT latitude, longitude FROM SC_Data.Location WHERE uid = ?", id)
	if rs.%Next() && (rs.latitude '= "") quit $listbuild(rs.latitude, rs.longitude)
	// Harrisburg, PA - the CrunchCo distribution center
	quit $listbuild("40.264070", "-76.795410")
}

ClassMethod RunPy(mode As %String, lat As %String, lon As %String, locationId As %String, threshold As %Numeric) As %String [ Language = python ]
{
import json, datetime as dt, urllib.request, math, iris

def run(sql, *args):
    # IRIS raises SQLCODE 100 for a DELETE/UPDATE that touches no rows
    try:
        return iris.sql.exec(sql, *args)
    except Exception as e:
        if str(getattr(e, 'sqlcode', '')) != '100':
            raise

now = dt.datetime.now().replace(minute=0, second=0, microsecond=0)
hours, source, note = [], None, ''

if mode != 'sample':
    try:
        url = ('https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s'
               '&hourly=relative_humidity_2m,temperature_2m&past_days=1&forecast_days=3&timezone=America%%2FNew_York') % (lat, lon)
        with urllib.request.urlopen(url, timeout=15) as r:
            data = json.loads(r.read().decode())
        h = data['hourly']
        for t, rh, temp in zip(h['time'], h['relative_humidity_2m'], h['temperature_2m']):
            if rh is not None:
                hours.append((t.replace('T', ' ') + ':00', float(rh), temp))
        source = 'open-meteo'
        # Open-Meteo times are local warehouse time; compare against local "now"
        tz_now = dt.datetime.utcnow() + dt.timedelta(seconds=data.get('utc_offset_seconds', 0))
        now = tz_now.replace(minute=0, second=0, microsecond=0)
    except Exception as e:
        note = 'Weather service unreachable (%s), showing the sample storm forecast' % type(e).__name__

if not hours:
    # Demo forecast: a nor'easter rolls in tomorrow afternoon, damp air for ~14 hours
    source = 'sample'
    start = now - dt.timedelta(hours=24)
    for i in range(24 * 4):
        t = start + dt.timedelta(hours=i)
        x = i - 24
        base = 62 + 8 * math.sin((t.hour - 4) / 24 * 2 * math.pi)
        storm = 30 * math.exp(-((x - 34) / 8.0) ** 2)
        rh = max(35, min(98, round(base + storm)))
        temp = round(1 + 4 * math.sin((t.hour - 9) / 24 * 2 * math.pi) - storm / 15, 1)
        hours.append((t.strftime('%Y-%m-%d %H:%M:%S'), float(rh), temp))
    if not note:
        note = 'Sample storm forecast (demo mode)'

fetched = dt.datetime.now().strftime('%Y-%m-%d %H:%M:%S')
run('DELETE FROM MondayDesk_Humidity.Reading WHERE locationId = ?', locationId)
ins = iris.sql.prepare('INSERT INTO MondayDesk_Humidity.Reading (locationId, readingTime, relativeHumidity, temperatureC, source, fetchedAt) VALUES (?,?,?,?,?,?)')
for t, rh, temp in hours:
    ins.execute(locationId, t, rh, temp, source, fetched)

# damp spells in the next 48 hours
horizon = now + dt.timedelta(hours=48)
future = [(dt.datetime.fromisoformat(t), rh) for t, rh, _ in hours if now <= dt.datetime.fromisoformat(t) <= horizon]
spells, cur = [], None
for t, rh in future:
    if rh >= threshold:
        if cur is None:
            cur = {'start': t, 'end': t, 'peak': rh, 'hours': 0}
        cur['end'] = t
        cur['peak'] = max(cur['peak'], rh)
        cur['hours'] += 1
    elif cur is not None:
        spells.append(cur)
        cur = None
if cur is not None:
    spells.append(cur)

# humidity-sensitive stock currently in the warehouse
sens = [s.strip() for s in iris.cls('MondayDesk.Humidity.Feed')._GetParameter('SENSITIVE').split(',')]
marks = ','.join('?' * len(sens))
rs = iris.sql.exec(
    'SELECT p.uid, MAX(%EXACT(p.name)), SUM(i.quantity) qty FROM SC_Data.ProductInventory i JOIN SC_Data.Product p ON p.uid = i.productId '
    'WHERE i.siteLocationId = ? AND (p.productCategory IN (' + marks + ') OR p.productFamily IN (' + marks + ')) '
    'GROUP BY p.uid ORDER BY qty DESC', locationId, *sens, *sens)
atrisk = [{'item': r[0], 'name': r[1], 'quantity': float(r[2] or 0)} for r in rs]

issues = []
stamp = dt.datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S')
# open weather issues we raised before: match a spell to one of them instead of opening a duplicate
openw = []
for r in iris.sql.exec("SELECT uid, issueData FROM SC_Data.Issue WHERE issueCategory = 'Weather' AND source = 'MondayDesk' AND status <> 'closed'"):
    try:
        d = json.loads(r[1] or '{}')
        openw.append((r[0], dt.datetime.fromisoformat(d['start']), dt.datetime.fromisoformat(d['end'])))
    except Exception:
        openw.append((r[0], None, None))
used = set()
for sp in spells:
    sev = 3 if sp['peak'] >= 90 else 2
    desc = ('Damp air at the warehouse: %d%% RH peak for %d h from %s. Move cookies and candy away from the dock doors.'
            % (sp['peak'], sp['hours'], sp['start'].strftime('%a %d %b %H:00')))[:128]
    data = json.dumps({'peakRH': sp['peak'], 'start': sp['start'].isoformat(), 'end': sp['end'].isoformat(),
                       'hours': sp['hours'], 'threshold': threshold, 'source': source,
                       'atRisk': [a['item'] for a in atrisk]})[:512]
    match = next((u for u, s, e in openw if u not in used and s and abs((s - sp['start']).total_seconds()) <= 24 * 3600), None)
    if match:
        used.add(match)
        run('UPDATE SC_Data.Issue SET description = ?, issueData = ?, severity = ?, lastUpdatedTime = ? WHERE uid = ?',
            desc, data, sev, stamp, match)
        issues.append({'uid': match, 'action': 'updated', 'description': desc})
        continue
    uid = 'MONDAYDESK-HUMIDITY-%s-%s' % (locationId, sp['start'].strftime('%Y%m%d%H'))
    try:
        iris.sql.exec('INSERT INTO SC_Data.Issue (uid, issueCategory, description, issueData, impactedObjectType, impactedObjectId, '
                      'issueRegion, processName, severity, urgency, source, status, triggerType, triggerObjectId, lastUpdatedTime) '
                      'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
                      uid, 'Weather', desc, data, 'Location', locationId, 'Warehouse', 'MondayDesk Humidity Feed',
                      sev, 2, 'MondayDesk', 'open', 'externalEvent', locationId, stamp)
        used.add(uid)
        issues.append({'uid': uid, 'action': 'created', 'description': desc})
    except Exception:
        pass  # created a moment ago by a parallel run
# spells that are over, or vanished from the forecast, close their issue
for u, s, e in openw:
    if u not in used:
        run("UPDATE SC_Data.Issue SET status = 'closed', resolutionType = 'noLongerValid', "
            "resolutionNote = 'Damp spell is over or no longer in the forecast', closeTime = ?, lastUpdatedTime = ? WHERE uid = ?",
            stamp, stamp, u)
        issues.append({'uid': u, 'action': 'closed'})

return json.dumps({'source': source, 'note': note, 'hours': len(hours), 'threshold': threshold,
                   'spells': [{'start': s['start'].isoformat(), 'end': s['end'].isoformat(), 'peak': s['peak'], 'hours': s['hours']} for s in spells],
                   'issues': issues, 'atRisk': atrisk})
}

}
