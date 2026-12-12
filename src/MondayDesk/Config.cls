/// Settings for Sam's Monday Desk.
/// <p>The CrunchCo dataset is a snapshot taken on Friday 11 Dec 2026, so "today" for the desk
/// defaults to the following Monday morning: 14 Dec 2026, 08:00. Set it with
/// <code>do ##class(MondayDesk.Config).SetAsOf("2026-12-21 08:00:00")</code>
/// or use "live" to follow the real clock.</p>
Class MondayDesk.Config
{

Parameter DEFAULTASOF = "2026-12-14 08:00:00";

/// Lots that expire within this many days of the as-of date are too close to ship.
Parameter SHIPWINDOWDAYS = 21;

/// Relative humidity (percent) at which soft goods start to go stale in the drafty zones.
Parameter HUMIDITYTHRESHOLD = 80;

/// Warehouse location that the weather feed is fetched for.
Parameter WAREHOUSE = "LOC-WARE-001";

/// The as-of moment as an ODBC timestamp (YYYY-MM-DD HH:MM:SS)
ClassMethod AsOf() As %String
{
	set v = $get(^MondayDesk("asOf"), ..#DEFAULTASOF)
	if v = "live" quit $zdatetime($horolog, 3)
	quit v
}

/// The as-of date as $horolog day number
ClassMethod AsOfH() As %Integer
{
	quit $zdateh($piece(..AsOf(), " "), 3)
}

ClassMethod SetAsOf(value As %String = "") As %Status
{
	if value = "" { kill ^MondayDesk("asOf") } else { set ^MondayDesk("asOf") = value }
	// cube dimensions such as "expiry bucket" and "lateness" depend on the as-of date
	set sc = ##class(MondayDesk.Setup).BuildCubes(0)
	if $$$ISOK(sc) do ##class(MondayDesk.Desk).RaiseSupplierIssues()
	quit sc
}

ClassMethod ShipWindowDays() As %Integer
{
	quit $get(^MondayDesk("shipWindowDays"), ..#SHIPWINDOWDAYS)
}

ClassMethod HumidityThreshold() As %Numeric
{
	quit $get(^MondayDesk("humidityThreshold"), ..#HUMIDITYTHRESHOLD)
}

/// Days from the as-of date to an ODBC timestamp (negative = in the past)
ClassMethod DaysFromAsOf(ts As %String) As %Integer [ SqlProc ]
{
	if ts = "" quit ""
	quit $zdateh($piece(ts, " "), 3) - ..AsOfH()
}

/// Exact (fractional) days from the as-of moment to an ODBC timestamp
ClassMethod ExactDaysFromAsOf(ts As %String) As %Numeric [ SqlProc ]
{
	if ts = "" quit ""
	set a = $zdatetimeh(..AsOf(), 3), b = $zdatetimeh(ts, 3)
	quit ($piece(b, ",") - $piece(a, ",")) + (($piece(b, ",", 2) - $piece(a, ",", 2)) / 86400)
}

/// Expiry bucket of an inventory lot, relative to the as-of moment.
/// "Too close to ship" = expires before as-of + ship window (21 days).
ClassMethod ExpiryBucket(expiration As %String) As %String [ SqlProc ]
{
	if expiration = "" quit "No expiry date"
	set days = ..ExactDaysFromAsOf(expiration)
	if days < 0 quit "1 Expired"
	if days < ..ShipWindowDays() quit "2 Too close to ship"
	if days < 60 quit "3 Use soon"
	quit "4 Fresh"
}

/// Delivery outcome of an inbound supplier shipment
ClassMethod DeliveryOutcome(delivered As %String, committed As %String, eta As %String) As %String [ SqlProc ]
{
	if delivered '= "" {
		quit $select($zdatetimeh(delivered, 3) ] $zdatetimeh(committed, 3): "Late", 1: "On time")
	}
	// still on the road
	if (eta '= "") && (..DaysFromAsOf(eta) < 0) quit "Overdue in transit"
	if (committed '= "") && (eta '= "") && ($zdatetimeh(eta, 3) ] $zdatetimeh(committed, 3)) quit "Will be late"
	quit "In transit"
}

/// Days late of a delivered shipment (0 when on time)
ClassMethod DaysLate(delivered As %String, committed As %String) As %Integer [ SqlProc ]
{
	if (delivered = "") || (committed = "") quit ""
	set d = $zdateh($piece(delivered, " "), 3) - $zdateh($piece(committed, " "), 3)
	quit $select(d > 0: d, 1: 0)
}

/// Lateness of a store (sales) order, relative to the as-of date
ClassMethod OrderLateness(status As %String, committedShip As %String) As %String [ SqlProc ]
{
	if (status = "Closed") || (status = "FullShip") quit "Shipped"
	if committedShip = "" quit "No ship date"
	set d = ..DaysFromAsOf(committedShip)
	if d < 0 quit "Late"
	if d < 7 quit "Due this week"
	quit "On track"
}

}
