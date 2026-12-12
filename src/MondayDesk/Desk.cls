/// The logic behind Sam's Monday Desk: turns SCO data into a short, ranked list of things to do.
/// Every method returns JSON text so the REST layer stays thin.
Class MondayDesk.Desk
{

/// KPI values from the SCO KPI framework (same code as GET /api/SC/scbi/v1/kpi/values/{name})
ClassMethod KpiValues() As %DynamicArray
{
	new %request, %response
	set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
	set out = []
	// the SCO API implementation writes debug output; keep it off the HTTP response
	set io = $io, null = "/dev/null"
	open null:("WNS"):2
	set redirected = $test
	if redirected use null
	set iter = ##class(MondayDesk.Setup).KpiDefinitions().%GetIterator()
	while iter.%GetNext(, .def) {
		set entry = {"name": (def.name), "label": (def.label), "description": (def.description),
		             "watching": (def.watchingThreshold), "warning": (def.warningThreshold),
		             "valueType": (def.deepseeKpiSpec.valueType)}
		try {
			set v = ##class(SC.Core.API.KPI.KpiApiImpl).GetKpiValue(def.name)
			if $isobject(v) && $isobject(v.values) && (v.values.%Size() > 0) {
				set entry.value = v.values.%Get(0).value
				if $isobject(v.values.%Get(0).details) set entry.details = v.values.%Get(0).details
			}
		} catch ex {
			set entry.error = ex.DisplayString()
		}
		do out.%Push(entry)
	}
	if redirected { use io  close null }
	quit out
}

/// Everything the dashboard shows, in one call
ClassMethod Brief() As %String
{
	set kpis = ..KpiValues()
	quit ..BriefPy(##class(MondayDesk.Config).AsOf(), ##class(MondayDesk.Config).ShipWindowDays(),
	               ##class(MondayDesk.Config).HumidityThreshold(), ##class(MondayDesk.Config).#WAREHOUSE, kpis.%ToJSON())
}

/// Raise (or update) one SCO issue per short part and late supplier, so supplier delays that block
/// store orders show up in SCO Issue Management next to the weather issues.
/// Issues that no longer apply are closed with resolution type "noLongerValid".
ClassMethod RaiseSupplierIssues() As %String
{
	set brief = ..BriefPy(##class(MondayDesk.Config).AsOf(), ##class(MondayDesk.Config).ShipWindowDays(),
	                      ##class(MondayDesk.Config).HumidityThreshold(), ##class(MondayDesk.Config).#WAREHOUSE, "[]")
	quit ..SupplierIssuesPy(brief)
}

ClassMethod SupplierIssuesPy(briefJson As %String) As %String [ Language = python ]
{
import json, datetime as dt, iris

def run(sql, *args):
    try:
        return iris.sql.exec(sql, *args)
    except Exception as e:
        if str(getattr(e, 'sqlcode', '')) != '100':
            raise

b = json.loads(briefJson)
late_count = b['lateOrders']['blockedCount']
stamp = dt.datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S')
seen, out = set(), []
for bn in b['bottlenecks']:
    lateSup = [s for s in bn['inboundBySupplier'] if s['flag'] != 'on track']
    uid = 'MONDAYDESK-SUPPLY-%s' % bn['item']
    seen.add(uid)
    if lateSup:
        worst = max(lateSup, key=lambda s: (s['daysOverdue'], s['quantity']))
        stuck = sum(s['quantity'] for s in lateSup)
        desc = ('%s: short %d; %d units on %d late trucks (worst %s, %d d past ETA)'
                % (bn['name'], bn['shortfall'], stuck, len(lateSup), worst['supplier'], worst['daysOverdue']))[:128]
    else:
        desc = ('%s short %d for store orders and nothing on the road: order more.' % (bn['name'], bn['shortfall']))[:128]
    data = json.dumps({'item': bn['item'], 'shortfall': bn['shortfall'], 'baskets': bn['baskets'], 'asOf': b['asOf'],
                       'late': [{'supplier': s['supplier'], 'quantity': s['quantity'], 'daysOverdue': s['daysOverdue'], 'flag': s['flag']} for s in lateSup]})[:512]
    sev = 3 if bn['shortfall'] >= 100 else 2
    row = next(iter(iris.sql.exec('SELECT ID, status FROM SC_Data.Issue WHERE uid = ?', uid)), None)
    if row is None:
        try:
            iris.sql.exec('INSERT INTO SC_Data.Issue (uid, issueCategory, description, issueData, impactedObjectType, impactedObjectId, '
                          'issueRegion, processName, severity, urgency, source, status, triggerType, triggerObjectId, lastUpdatedTime) '
                          'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
                          uid, 'Supplier delay', desc, data, 'Product', bn['item'], 'Warehouse', 'MondayDesk Supplier Watch',
                          sev, 1, 'MondayDesk', 'open', 'KPI', 'MondayDesk_OverdueInbound', stamp)
            out.append({'uid': uid, 'action': 'created'})
            continue
        except Exception:
            row = next(iter(iris.sql.exec('SELECT ID, status FROM SC_Data.Issue WHERE uid = ?', uid)), None)
    if row is not None and row[1] != 'closed':
        run('UPDATE SC_Data.Issue SET description = ?, issueData = ?, severity = ?, lastUpdatedTime = ? WHERE uid = ?', desc, data, sev, stamp, uid)
        out.append({'uid': uid, 'action': 'updated'})
# close supplier issues that no longer apply (stock arrived, date moved on)
for r in list(iris.sql.exec("SELECT uid FROM SC_Data.Issue WHERE uid %STARTSWITH 'MONDAYDESK-SUPPLY-' AND status <> 'closed'")):
    if r[0] not in seen:
        run("UPDATE SC_Data.Issue SET status = 'closed', resolutionType = 'noLongerValid', resolutionNote = 'No longer blocking store orders', "
            "closeTime = ?, lastUpdatedTime = ? WHERE uid = ?", stamp, stamp, r[0])
        out.append({'uid': r[0], 'action': 'closed'})
return json.dumps(out)
}

/// Next lot to pick for an item: the in-stock lot that expires next, skipping expired lots and
/// lots that expire inside the ship window (default 21 days from the as-of moment).
ClassMethod NextLot(item As %String, asOf As %String = "", minDays As %Integer = "") As %String
{
	if asOf = "" set asOf = ##class(MondayDesk.Config).AsOf()
	if minDays = "" set minDays = ##class(MondayDesk.Config).ShipWindowDays()
	quit ..NextLotPy(item, asOf, minDays, ##class(MondayDesk.Config).#WAREHOUSE)
}

ClassMethod NextLotPy(item As %String, asOf As %String, minDays As %Integer, location As %String) As %String [ Language = python ]
{
import json, datetime as dt, iris

if len(asOf) == 10:
    asOf += ' 00:00:00'
now = dt.datetime.fromisoformat(asOf[:19])
cutoff = now + dt.timedelta(days=int(minDays))

# accept an item id (PART004) or part of its name (gingerbread)
rs = iris.sql.exec("SELECT uid, name FROM SC_Data.Product WHERE uid = ? OR %SQLUPPER(name) [ %SQLUPPER(?) ORDER BY uid", item, item)
products = [(r[0], r[1]) for r in rs]
exact = [p for p in products if p[0].upper() == item.upper()]
if exact:
    products = exact
if not products:
    return json.dumps({'item': item, 'found': False, 'message': 'No item matches "%s"' % item})
if len(products) > 1:
    return json.dumps({'item': item, 'found': False, 'message': 'Several items match, be more specific',
                       'matches': [{'item': p[0], 'name': p[1]} for p in products]})
pid, pname = products[0]

rs = iris.sql.exec("SELECT uid, lotNumber, quantity, expirationDate FROM SC_Data.ProductInventory "
                   "WHERE productId = ? AND siteLocationId = ? AND quantity > 0 ORDER BY expirationDate", pid, location)
lots, skipped, pick = [], [], None
for uid, lot, qty, exp in rs:
    e = dt.datetime.fromisoformat(str(exp)[:19]) if exp else None
    rec = {'inventoryId': uid, 'lot': lot, 'quantity': float(qty), 'expires': str(exp)[:19] if exp else None,
           'daysLeft': None if e is None else round((e - now).total_seconds() / 86400, 1)}
    if e is not None and e < now:
        rec['reason'] = 'expired'
        skipped.append(rec)
    elif e is not None and e < cutoff:
        rec['reason'] = 'expires within %d days' % int(minDays)
        skipped.append(rec)
    elif pick is None:
        pick = rec
    else:
        lots.append(rec)

return json.dumps({'item': pid, 'name': pname, 'found': True, 'asOf': asOf[:19], 'minDaysLeft': int(minDays),
                   'nextLot': pick, 'skipped': skipped, 'laterLots': lots,
                   'message': None if pick else 'No lot of %s can ship: every lot is expired or expires within %d days' % (pname, int(minDays))})
}

ClassMethod BriefPy(asOf As %String, window As %Integer, threshold As %Numeric, location As %String, kpisJson As %String) As %String [ Language = python ]
{
import json, datetime as dt, collections, iris

now = dt.datetime.fromisoformat(asOf[:19])
cutoff = now + dt.timedelta(days=int(window))
week = now + dt.timedelta(days=7)

def q(sql, *a):
    return [list(r) for r in iris.sql.exec(sql, *a)]

def ts(v):
    return dt.datetime.fromisoformat(str(v)[:19]) if v not in (None, '') else None

def days(a, b):
    return round((a - b).total_seconds() / 86400, 1)

names = {r[0]: r[1] for r in q("SELECT uid, name FROM SC_Data.Product")}
sup_names = {r[0]: r[1] for r in q("SELECT uid, name FROM SC_Data.Supplier")}
cust_names = {r[0]: r[1] for r in q("SELECT uid, name FROM SC_Data.Customer")}

# ---------- inventory & expiry ----------
lots = q("SELECT uid, productId, lotNumber, quantity, expirationDate FROM SC_Data.ProductInventory "
         "WHERE siteLocationId = ? AND quantity > 0", location)
shippable, total = collections.Counter(), collections.Counter()
expired, closeToExp, packFirst = [], [], {}
for uid, pid, lot, qty, exp in lots:
    qty = float(qty or 0)
    e = ts(exp)
    total[pid] += qty
    rec = {'item': pid, 'name': names.get(pid, pid), 'lot': lot, 'quantity': qty,
           'expires': str(exp)[:19] if exp else None, 'daysLeft': days(e, now) if e else None}
    if e is not None and e < now:
        expired.append(rec)
    elif e is not None and e < cutoff:
        closeToExp.append(rec)
    else:
        shippable[pid] += qty
        if pid not in packFirst or (e and ts(packFirst[pid]['expires']) and e < ts(packFirst[pid]['expires'])):
            packFirst[pid] = rec
expired.sort(key=lambda r: r['daysLeft'])
closeToExp.sort(key=lambda r: r['daysLeft'])

# ---------- baskets: how many can be built from shippable stock ----------
bom = collections.defaultdict(list)
for pid, item, qty in q("SELECT productId, itemId, quantity FROM SC_Data.BOM WHERE substituteFor IS NULL"):
    bom[pid].append((item, float(qty or 1)))

# open store order demand per basket
lines = q("SELECT l.productId, l.quantity, l.value, o.uid, o.customerId, o.orderStatus, o.committedShipDate, o.orderValue "
          "FROM SC_Data.SalesOrderLine l JOIN SC_Data.SalesOrder o ON o.uid = l.salesOrderId "
          "WHERE o.orderStatus IN ('Open', 'PartialShip')")
late_units, week_units, late_orders, late_value = collections.Counter(), collections.Counter(), {}, 0.0
late_by_store = collections.defaultdict(lambda: {'orders': set(), 'value': 0.0, 'oldest': None})
for pid, qty, val, oid, cust, st, cship, oval in lines:
    c = ts(cship)
    qty = float(qty or 0)
    # late = committed ship date before the as-of day (same rule as the SCO KPI)
    if c and c.date() < now.date():
        late_units[pid] += qty
        if oid not in late_orders:
            late_orders[oid] = {'order': oid, 'store': cust_names.get(cust, cust), 'committedShip': str(cship)[:10],
                                'daysLate': days(now, c), 'value': float(oval or 0), 'baskets': collections.Counter()}
            s = late_by_store[cust_names.get(cust, cust)]
            s['orders'].add(oid); s['value'] += float(oval or 0)
            s['oldest'] = max(s['oldest'] or 0, days(now, c))
        late_orders[oid]['baskets'][pid] += qty
    elif c and c.date() < week.date():
        week_units[pid] += qty

def buildable_from(stock, pid):
    comps = bom.get(pid) or []
    if not comps:
        return 0, None
    per = [(item, int(stock.get(item, 0) // need)) for item, need in comps]
    lim = min(per, key=lambda x: x[1])
    return lim[1], lim[0]

# late orders that can ship right now: allocate good stock part by part, oldest order first
budget = dict(shippable)
ready, blocked = [], []
for o in sorted(late_orders.values(), key=lambda o: -o['daysLate']):
    need = collections.Counter()
    for p, n in o['baskets'].items():
        for item, per in bom.get(p, []):
            need[item] += per * n
    missing = [item for item, n in need.items() if budget.get(item, 0) < n]
    if not missing:
        for item, n in need.items():
            budget[item] -= n
    o2 = dict(o)
    o2['baskets'] = [{'product': p, 'name': names.get(p, p), 'units': n} for p, n in o['baskets'].items()]
    if missing:
        o2['missing'] = [names.get(i, i) for i in missing]
        blocked.append(o2)
    else:
        ready.append(o2)

# part-level demand from late orders + orders due this week, against good stock
demand = collections.Counter()
demand_baskets = collections.defaultdict(set)
for pid, comps in bom.items():
    units = late_units[pid] + week_units[pid]
    for item, per in comps:
        demand[item] += per * units
        if units:
            demand_baskets[item].add(pid)

baskets = []
for pid in sorted(bom):
    n, lim = buildable_from(shippable, pid)
    short_parts = [i for i, _ in bom[pid] if demand[i] > shippable[i]]
    baskets.append({'product': pid, 'name': names.get(pid, pid), 'buildable': n,
                    'limitingItem': lim, 'limitingName': names.get(lim, lim),
                    'lateUnits': late_units[pid], 'dueThisWeekUnits': week_units[pid],
                    'shortParts': [names.get(i, i) for i in short_parts]})

# ---------- suppliers ----------
ships = q("SELECT uid, supplierId, status, estimatedTimeOfArrival, committedTimeOfArrival, deliveredDateTime FROM SC_Data.SupplyShipment")
sup = collections.defaultdict(lambda: {'delivered': 0, 'onTime': 0, 'daysLateSum': 0.0, 'lateCount': 0,
                                       'inTransit': 0, 'overdue': 0, 'willBeLate': 0})
inbound = {}
for uid, sid, st, eta, com, dlv in ships:
    s = sup[sid]
    d, c, e = ts(dlv), ts(com), ts(eta)
    if d:
        s['delivered'] += 1
        if c and d > c:
            s['lateCount'] += 1
            s['daysLateSum'] += (d - c).total_seconds() / 86400
        else:
            s['onTime'] += 1
    else:
        s['inTransit'] += 1
        flag = 'on track'
        if e and e < now:
            s['overdue'] += 1; flag = 'overdue'
        elif e and c and e > c:
            s['willBeLate'] += 1; flag = 'will be late'
        inbound[uid] = {'shipment': uid, 'supplierId': sid, 'supplier': sup_names.get(sid, sid), 'eta': str(eta)[:10] if eta else None,
                        'committed': str(com)[:10] if com else None, 'flag': flag,
                        'daysOverdue': days(now, e) if (e and e < now) else 0}
suppliers = []
for sid, s in sup.items():
    suppliers.append({'supplierId': sid, 'name': sup_names.get(sid, sid),
                      'onTimePct': round(100 * s['onTime'] / s['delivered']) if s['delivered'] else None,
                      'delivered': s['delivered'], 'late': s['lateCount'],
                      'avgDaysLate': round(s['daysLateSum'] / s['lateCount'], 1) if s['lateCount'] else 0,
                      'inTransit': s['inTransit'], 'overdue': s['overdue'], 'willBeLate': s['willBeLate']})
suppliers.sort(key=lambda s: (s['onTimePct'] if s['onTimePct'] is not None else 999))

# inbound quantities per part (open shipments only)
inb_part = collections.defaultdict(list)
for sid, pid, qty in q("SELECT supplyShipmentId, productId, quantityShipped FROM SC_Data.SupplyShipmentLine"):
    if sid in inbound:
        r = dict(inbound[sid]); r['quantity'] = float(qty or 0)
        inb_part[pid].append(r)

# ---------- bottleneck parts: good stock can't cover what stores are waiting for ----------
bottlenecks = []
for item, need in demand.items():
    if need > shippable[item]:
        inb = sorted(inb_part.get(item, []), key=lambda r: (r['eta'] or ''))
        by_sup = collections.defaultdict(lambda: {'quantity': 0.0, 'overdue': 0.0, 'eta': None, 'flag': 'on track', 'daysOverdue': 0})
        for r in inb:
            s = by_sup[r['supplier']]
            s['quantity'] += r['quantity']
            if r['flag'] == 'overdue':
                s['overdue'] += r['quantity']; s['flag'] = 'overdue'
                s['daysOverdue'] = max(s['daysOverdue'], r['daysOverdue'])
            elif r['flag'] == 'will be late' and s['flag'] == 'on track':
                s['flag'] = 'will be late'
            s['eta'] = min(filter(None, [s['eta'], r['eta']])) if (s['eta'] or r['eta']) else None
        bottlenecks.append({'item': item, 'name': names.get(item, item), 'shippable': shippable[item], 'onHand': total[item],
                            'needed': need, 'shortfall': need - shippable[item],
                            'baskets': sorted(names.get(p, p) for p in demand_baskets[item]),
                            'inbound': inb,
                            'inboundBySupplier': sorted([dict(v, supplier=k) for k, v in by_sup.items()], key=lambda v: (-v['overdue'], v['eta'] or ''))})
bottlenecks.sort(key=lambda b: -b['shortfall'])

# ---------- revenue ----------
revenue = [{'product': r[0], 'name': names.get(r[0], r[0]), 'revenue': round(float(r[1] or 0), 2), 'units': float(r[2] or 0)}
           for r in q("SELECT productId, SUM(value), SUM(quantity) FROM SC_Data.SalesOrderLine GROUP BY productId")]
revenue.sort(key=lambda r: -r['revenue'])

# ---------- humidity ----------
rd = q("SELECT readingTime, relativeHumidity, temperatureC, source, fetchedAt FROM MondayDesk_Humidity.Reading "
       "WHERE locationId = ? ORDER BY readingTime", location)
readings = [{'t': str(r[0])[:16], 'rh': float(r[1]), 'temp': float(r[2]) if r[2] is not None else None} for r in rd]
hsource = rd[0][3] if rd else None
fetched = str(rd[0][4])[:16] if rd else None
issues = [{'id': r[0], 'uid': r[1], 'category': r[2], 'description': r[3], 'severity': r[4], 'status': r[5],
           'created': str(r[6])[:16] if r[6] else None, 'data': r[7]}
          for r in q("SELECT ID, uid, issueCategory, description, severity, status, recordCreatedTime, issueData FROM SC_Data.Issue "
                     "WHERE status <> 'closed' ORDER BY severity DESC, ID DESC")]
spells = []
for i in issues:
    if i['category'] == 'Weather' and i['data']:
        try:
            spells.append(json.loads(i['data']))
        except Exception:
            pass

# ---------- the Monday list ----------
actions = []
for bn in bottlenecks[:3]:
    sups = bn['inboundBySupplier']
    if sups:
        top = sups[0]
        when = ('%.0f days past its ETA' % top['daysOverdue']) if top['flag'] == 'overdue' else ('ETA %s, %s' % (top['eta'], top['flag']))
        others = '; also on the road: ' + ', '.join('%d from %s (%s)' % (s['quantity'], s['supplier'], s['flag']) for s in sups[1:3]) if len(sups) > 1 else ''
        detail = ('Stores are waiting for baskets that need %d %s, but only %d good units are on the shelf (short %d). '
                  '%s has %d units on the road, %s%s. Blocks: %s.'
                  % (bn['needed'], bn['name'], bn['shippable'], bn['shortfall'], top['supplier'], top['quantity'], when, others,
                     ', '.join(bn['baskets'])))
        actions.append({'area': 'Suppliers', 'priority': 1, 'title': 'Call %s about %s' % (top['supplier'], bn['name']),
                        'detail': detail, 'target': 'suppliers'})
    else:
        actions.append({'area': 'Suppliers', 'priority': 1, 'title': 'Order more %s' % bn['name'],
                        'detail': 'Short %d units for open store orders and nothing on the road. Blocks: %s.'
                                  % (bn['shortfall'], ', '.join(bn['baskets'])), 'target': 'suppliers'})
if ready:
    actions.append({'area': 'Orders', 'priority': 1,
                    'title': 'Pack and ship %d of %d late store orders today' % (len(ready), len(late_orders)),
                    'detail': 'Good stock covers every basket on these orders, oldest first: %s.%s'
                              % (', '.join('%s (%s days late)' % (o['store'], int(o['daysLate'])) for o in ready[:3]),
                                 (' %d more wait for %s.' % (len(blocked), ', '.join(sorted({m for o in blocked for m in o['missing']})))) if blocked else ''),
                    'target': 'orders'})
for sp in spells[:1]:
    st = dt.datetime.fromisoformat(sp['start'])
    actions.append({'area': 'Weather', 'priority': 1 if sp['peakRH'] >= 90 else 2,
                    'title': 'Damp air %s: protect cookies and candy' % st.strftime('%a %H:00'),
                    'detail': 'Humidity reaches %d%% for %d hours. Move cookies, candy canes, peppermint bark and popcorn tins away from the dock doors before then.'
                              % (sp['peakRH'], sp['hours']), 'target': 'weather'})
if expired:
    actions.append({'area': 'Stock', 'priority': 2,
                    'title': 'Pull %d expired lots off the shelf' % len(expired),
                    'detail': '%d units: %s.' % (sum(l['quantity'] for l in expired),
                                                  ', '.join('%s %s' % (l['name'], l['lot']) for l in expired[:4])),
                    'target': 'stock'})
if closeToExp:
    units = sum(l['quantity'] for l in closeToExp)
    actions.append({'area': 'Stock', 'priority': 2,
                    'title': '%d units expire before they could reach a store' % units,
                    'detail': '%d lots expire within %d days. Offer them as staff sale or donation, and pick the next good lot instead (see "Pack first").'
                              % (len(closeToExp), int(window)), 'target': 'stock'})
worst = [s for s in suppliers if s['onTimePct'] is not None][:1]
if worst:
    w = worst[0]
    actions.append({'area': 'Suppliers', 'priority': 3,
                    'title': '%s: only %d%% on time' % (w['name'], w['onTimePct']),
                    'detail': '%d of %d deliveries were late, by %.1f days on average. Bring it to the next supplier review.'
                              % (w['late'], w['delivered'], w['avgDaysLate']), 'target': 'suppliers'})
actions.sort(key=lambda a: a['priority'])

stores = sorted([{'store': k, 'orders': len(v['orders']), 'value': round(v['value'], 2), 'oldestDaysLate': v['oldest']}
                 for k, v in late_by_store.items()], key=lambda s: -s['orders'])

return json.dumps({
    'asOf': asOf[:19], 'shipWindowDays': int(window), 'humidityThreshold': threshold,
    'kpis': json.loads(kpisJson),
    'actions': actions,
    'suppliers': suppliers,
    'bottlenecks': bottlenecks,
    'baskets': baskets,
    'lateOrders': {'count': len(late_orders), 'value': round(sum(o['value'] for o in late_orders.values()), 2),
                   'readyToShip': ready[:25], 'readyCount': len(ready), 'blockedCount': len(blocked),
                   'blocked': blocked[:25], 'byStore': stores},
    'stock': {'expired': expired, 'closeToExpiry': closeToExp,
              'packFirst': sorted(packFirst.values(), key=lambda r: r['item']),
              'shippableUnits': sum(shippable.values()), 'onHandUnits': sum(total.values())},
    'revenue': revenue,
    'humidity': {'source': hsource, 'fetchedAt': fetched, 'readings': readings, 'spells': spells},
    'issues': issues,
}, default=str)
}

}
