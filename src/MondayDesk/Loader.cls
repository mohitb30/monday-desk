/// Loads the CrunchCo "Holiday Rush" CSV snapshot into the SCO canonical data model (SC.Data.*).
/// CSV business IDs go into the SCO <b>uid</b> column, so every SCO API and cube sees the data
/// exactly as if it had come through the SCO Data API.
Class MondayDesk.Loader
{

/// Load every file of the dataset folder. Safe to run again: it clears the target tables first.
ClassMethod LoadAll(dir As %String = "/opt/monday/dataset") As %Status
{
	set sc = $$$OK
	try {
		set result = ..LoadPy(dir)
		write result, !
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

ClassMethod LoadPy(dir As %String) As %String [ Language = python ]
{
import csv, os, iris, urllib.request

# CSVs that are not in the folder are downloaded from the organizers' repo at a pinned commit
# (used by the IPM install, where only the code is shipped)
SRC = 'https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/90f15b90705043aab2cd79092db925acc3604a62/dataset/'

def ts(v):
    # SCO stores dates as %TimeStamp: 'YYYY-MM-DD HH:MM:SS'
    if v is None or v == '':
        return None
    v = v.strip()
    if len(v) == 10:
        return v + ' 00:00:00'
    return v[:19]

def num(v):
    return None if v in (None, '') else float(v)

def s(v):
    return None if v in (None, '') else v

# file -> (table, [(csvColumn, scoColumn, converter)])
M = {
 'locations.csv': ('SC_Data.Location', [('ID','uid',s),('Name','name',s),('Type','type',s),('Status','status',s),
     ('Street','street',s),('City','city',s),('State','stateProvince',s),('Country','country',s),('Zip','postalCode',s),
     ('Coordinates','coordinates',s)]),
 'suppliers.csv': ('SC_Data.Supplier', [('ID','uid',s),('Name','name',s),('Type','type',s),('Status','status',s),
     ('PrimaryLocation','primaryLocationId',s)]),
 'customers.csv': ('SC_Data.Customer', [('ID','uid',s),('Name','name',s),('Type','type',s),('Status','status',s),
     ('PrimaryLocation','primaryLocationId',s),('PrimaryLocation','shipToLocationId',s)]),
 'carriers.csv': ('SC_Data.Carrier', [('ID','uid',s),('Name','name',s),('Type','type',s),('Status','status',s)]),
 'products.csv': ('SC_Data.Product', [('ID','uid',s),('Name','name',s),('Type','type',s),('Brand','productBrand',s),
     ('Category','productCategory',s),('Family','productFamily',s)]),
 'BOM.csv': ('SC_Data.BOM', [('bomid','uid',s),('ProductId','productId',s),('ItemId','itemId',s),('Parent Item Id','parentItemId',s),
     ('Quantity','quantity',num),('Unit of Measure','unitOfMeasure',s),('SubstituteFor','substituteFor',s)]),
 'productInventory.csv': ('SC_Data.ProductInventory', [('id','uid',s),('LocationId','siteLocationId',s),('ProductId','productId',s),
     ('Quantity','quantity',num),('UoM','quantityUom',s),('ExpirationDate','expirationDate',ts)]),
 'inventoryThresholds.csv': ('SC_Data.InventoryThreshold', [('id','uid',s),('LocationId','siteLocationId',s),('ProductId','productId',s),
     ('UpperThreshold','quantityUpperThreshold',num),('LowerThreshold','quantityLowerThreshold',num)]),
 'demandPlan.csv': ('SC_Data.DemandPlan', [('ID','uid',s),('Product','productId',s),('Location','locationId',s),('StartDate','startDate',ts),
     ('PeriodLength','timeFrameDays',num),('Quantity','quantity',num),('QuantityUOM','quantityUom',s)]),
 'purchaseOrders.csv': ('SC_Data.PurchaseOrder', [('ID','uid',s),('SupplierId','supplierId',s),('Status','orderStatus',s),
     ('PlacedDate','orderPlacedDate',ts),('ShipTo','shipToLocationId',s),('OrderValue','orderValue',num),('ValueCurrency','orderCurrency',s),
     ('RequestShipDate','requestedShipDate',ts),('RequestedDeliveryDate','requestedDeliveryDate',ts)]),
 'purchaseOrderLines.csv': ('SC_Data.PurchaseOrderLine', [('ID','uid',s),('OrderId','purchaseOrderId',s),('lineNumber','lineNumber',s),
     ('ProductId','productId',s),('Quantity','quantity',num),('UoM','unitOfMeasure',s),('Status','status',s),('Value','value',num),
     ('Currency','valueCurrency',s)]),
 'salesOrders.csv': ('SC_Data.SalesOrder', [('ID','uid',s),('CustomerId','customerId',s),('Status','orderStatus',s),
     ('PlacedDate','orderPlacedDate',ts),('ShipTo','shipToLocationId',s),('OrderValue','orderValue',num),('ValueCurrency','orderCurrency',s),
     ('RequestShipDate','requestedShipDate',ts),('RequestedDeliveryDate','requestedDeliveryDate',ts),
     ('CommittedShipDate','committedShipDate',ts),('CommittedDeliveryDate','committedDeliveryDate',ts)]),
 'salesOrderLines.csv': ('SC_Data.SalesOrderLine', [('ID','uid',s),('OrderId','salesOrderId',s),('lineNumber','lineNumber',s),
     ('ProductId','productId',s),('Quantity','quantity',num),('UoM','unitOfMeasure',s),('Status','status',s),('Value','value',num),
     ('Currency','valueCurrency',s)]),
 'supplyShipments.csv': ('SC_Data.SupplyShipment', [('ID','uid',s),('SupplierId','supplierId',s),('Status','status',s),('CarrierID','carrierId',s),
     ('OriginId','originLocationId',s),('DestinationId','destinationLocationId',s),('ShipDate','actualShipDate',ts),
     ('ETA','estimatedTimeOfArrival',ts),('DeliveryDate','actualTimeOfArrival',ts),('DeliveryDate','deliveredDateTime',ts),
     ('RequestedDeliveryDate','requestedTimeOfArrival',ts),('CommittedDeliveryDate','committedTimeOfArrival',ts),
     ('TransportMode','transportMode',s),('LatestCoordinate','latestCoordinate',s)]),
 'supplyShipmentLines.csv': ('SC_Data.SupplyShipmentLine', [('ID','uid',s),('ShipmentId','supplyShipmentId',s),('lineNumber','lineNumber',s),
     ('OrderLineId','purchaseOrderLineId',s),('OrderId','purchaseOrderId',s),('OrderLineNumber','purchaseOrderLineNumber',s),
     ('ProductId','productId',s),('Quantity','quantityShipped',num),('UoM','unitOfMeasure',s)]),
 'salesShipments.csv': ('SC_Data.SalesShipment', [('ID','uid',s),('CustomerId','customerId',s),('Status','status',s),('CarrierID','carrierId',s),
     ('OriginId','originLocationId',s),('DestinationId','destinationLocationId',s),('ShipDate','actualShipDate',ts),
     ('ETA','estimatedTimeOfArrival',ts),('DeliveryDate','actualTimeOfArrival',ts),('DeliveryDate','deliveredDateTime',ts),
     ('RequestedDeliveryDate','requestedTimeOfArrival',ts),('CommittedDeliveryDate','committedTimeOfArrival',ts),
     ('TransportMode','transportMode',s),('LatestCoordinate','latestCoordinate',s)]),
 'salesShipmentLines.csv': ('SC_Data.SalesShipmentLine', [('ID','uid',s),('ShipmentId','salesShipmentId',s),('lineNumber','lineNumber',s),
     ('OrderLineId','salesOrderLineId',s),('OrderId','salesOrderId',s),('OrderLineNumber','salesOrderLineNumber',s),
     ('ProductId','productId',s),('Quantity','quantityShipped',num),('UoM','unitOfMeasure',s)]),
}

out = []
os.makedirs(dir, exist_ok=True)
for f in M:
    path = os.path.join(dir, f)
    if not os.path.exists(path):
        try:
            urllib.request.urlretrieve(SRC + f, path)
        except Exception as e:
            out.append(f'{f}: download failed ({type(e).__name__})')
for f, (table, cols) in M.items():
    path = os.path.join(dir, f)
    if not os.path.exists(path):
        out.append(f'{f}: missing, skipped')
        continue
    try:
        iris.sql.exec(f'DELETE %NOLOCK %NOCHECK FROM {table}')
    except Exception as e:
        if str(getattr(e, 'sqlcode', '')) == '100':
            pass
        else:
            raise Exception(f'delete {table}: {e} {getattr(e, "sqlcode", "")} {getattr(e, "message", "")}')
    names = [c[1] for c in cols]
    extra = []
    if table == 'SC_Data.Location':
        extra = ['latitude', 'longitude']
    if table == 'SC_Data.ProductInventory':
        extra = ['lotNumber', 'status', 'inventoryType']
    cache = {}
    n = 0
    with open(path, newline='', encoding='utf-8-sig') as fh:
        for row in csv.DictReader(fh):
            vals = [conv(row.get(c)) for c, _, conv in cols]
            if table == 'SC_Data.Location':
                lat, lon = (row.get('Coordinates') or ',').split(',')[:2]
                vals += [lat.strip() or None, lon.strip() or None]
            if table == 'SC_Data.ProductInventory':
                vals += ['LOT-' + row['id'][:8].upper(), 'Available', 'On Hand']
            # IRIS rejects None bound to %DateTime, so only insert the columns that have a value
            pairs = [(c, v) for c, v in zip(names + extra, vals) if v is not None]
            key = tuple(c for c, _ in pairs)
            if key not in cache:
                cache[key] = iris.sql.prepare(f'INSERT %NOLOCK INTO {table} ({",".join(key)}) VALUES ({",".join(["?"] * len(key))})')
            try:
                cache[key].execute(*[v for _, v in pairs])
            except Exception as e:
                raise Exception(f'{table} row {n+1}: {e} {getattr(e, "sqlcode", "")} {getattr(e, "message", "")}')
            n += 1
    out.append(f'{table}: {n} rows')
return '\n'.join(out)
}

}
