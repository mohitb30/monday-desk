/// Business service in the SCO production: pulls the humidity forecast every hour
/// (CallInterval = 3600) and raises SCO issues for damp spells.
Class MondayDesk.Humidity.Service Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
	set result = ##class(MondayDesk.Humidity.Feed).Run()
	$$$LOGINFO("Humidity feed: " _ $extract(result, 1, 900))
	// supplier delays that block store orders become SCO issues too
	set issues = ##class(MondayDesk.Desk).RaiseSupplierIssues()
	$$$LOGINFO("Supplier watch: " _ $extract(issues, 1, 900))
	quit $$$OK
}

}
