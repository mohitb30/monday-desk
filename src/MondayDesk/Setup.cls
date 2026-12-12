/// One-call installer for Sam's Monday Desk. Run by the Dockerfile at build time:
/// <code>do ##class(MondayDesk.Setup).Run()</code>
Class MondayDesk.Setup
{

Parameter CUBES = "MondayDeskSupplierDelivery,MondayDeskLotExpiry,MondayDeskStoreOrders,MondayDeskRevenue,MondayDeskHumidity";

ClassMethod Run(dataset As %String = "/opt/monday/dataset") As %Status
{
	set sc = $$$OK
	for step = "Load", "Humidity", "Cubes", "Kpis", "Issues", "WebApps" {
		write !, "== ", step, !
		try {
			if step = "Load" set sc = ##class(MondayDesk.Loader).LoadAll(dataset)
			if step = "Humidity" set sc = ##class(MondayDesk.Humidity.Feed).Install()
			if step = "Cubes" set sc = ..BuildCubes()
			if step = "Kpis" set sc = ..RegisterKpis()
			if step = "Issues" write ##class(MondayDesk.Desk).RaiseSupplierIssues(), !
			if step = "WebApps" set sc = ..CreateWebApps()
		} catch ex {
			set sc = ex.AsStatus()
		}
		if $$$ISERR(sc) { do $system.OBJ.DisplayError(sc) quit }
	}
	quit sc
}

/// Build all Monday Desk cubes and schedule a nightly rebuild
/// (expiry buckets and lateness move every day).
ClassMethod BuildCubes(verbose As %Boolean = 1) As %Status
{
	set sc = $$$OK
	for i = 1:1:$length(..#CUBES, ",") {
		set cube = $piece(..#CUBES, ",", i)
		set sc = ##class(%DeepSee.Utils).%BuildCube(cube, 1, 0)
		if $$$ISERR(sc) quit
		write:verbose cube, " built", !
	}
	quit sc
}

/// The SCO Business KPIs behind the dashboard, defined through the SCO KPI framework
/// (SC.Core.Analytics.KPI.KpiDefinition, the same objects as POST /api/SC/scbi/v1/kpi/definitions)
ClassMethod KpiDefinitions() As %DynamicArray
{
	quit [
	  {
	    "name": "MondayDesk_SupplierOnTime", "label": "Supplier on-time delivery",
	    "description": "Share of delivered supplier shipments that arrived on or before the committed date",
	    "type": "DeepSee", "baseObject": "SupplyShipment", "status": "Active",
	    "watchingThreshold": 80, "warningThreshold": 65, "issueKpi": false,
	    "deepseeKpiSpec": {
	      "namespace": "SC", "cube": "MondayDeskSupplierDelivery", "valueType": "percentage",
	      "kpiMeasure": "%COUNT",
	      "baseConditions": ["[Delivered].[H1].[Delivered].&[Delivered]"],
	      "kpiConditions": ["[Outcome].[H1].[Outcome].&[On time]"],
	      "kpiDimensions": [ {"name": "supplier", "label": "Supplier", "cubeDimension": "[Supplier].[H1].[Supplier]"} ]
	    }
	  },
	  {
	    "name": "MondayDesk_OverdueInbound", "label": "Overdue inbound shipments",
	    "description": "Supplier shipments still on the road after their ETA",
	    "type": "DeepSee", "baseObject": "SupplyShipment", "status": "Active",
	    "watchingThreshold": 5, "warningThreshold": 20, "issueKpi": false,
	    "deepseeKpiSpec": {
	      "namespace": "SC", "cube": "MondayDeskSupplierDelivery", "valueType": "raw",
	      "kpiMeasure": "%COUNT",
	      "kpiConditions": ["[Outcome].[H1].[Outcome].&[Overdue in transit]"],
	      "kpiDimensions": [ {"name": "supplier", "label": "Supplier", "cubeDimension": "[Supplier].[H1].[Supplier]"} ]
	    }
	  },
	  {
	    "name": "MondayDesk_ExpiringInventory", "label": "% inventory that can no longer ship",
	    "description": "Units that are expired or expire within the ship window (21 days)",
	    "type": "DeepSee", "baseObject": "ProductInventory", "status": "Active",
	    "watchingThreshold": 10, "warningThreshold": 25, "issueKpi": false,
	    "deepseeKpiSpec": {
	      "namespace": "SC", "cube": "MondayDeskLotExpiry", "valueType": "percentage",
	      "kpiMeasure": "Quantity",
	      "kpiConditions": ["[Shippable].[H1].[Shippable].&[Not shippable]"],
	      "kpiDimensions": [ {"name": "item", "label": "Item", "cubeDimension": "[Item].[H1].[Item]"} ]
	    }
	  },
	  {
	    "name": "MondayDesk_LateStoreOrders", "label": "Late store orders",
	    "description": "Open store orders past their committed ship date",
	    "type": "DeepSee", "baseObject": "SalesOrder", "status": "Active",
	    "watchingThreshold": 25, "warningThreshold": 75, "issueKpi": false,
	    "deepseeKpiSpec": {
	      "namespace": "SC", "cube": "MondayDeskStoreOrders", "valueType": "raw",
	      "kpiMeasure": "%COUNT",
	      "kpiConditions": ["[Lateness].[H1].[Lateness].&[Late]"],
	      "kpiDimensions": [ {"name": "store", "label": "Store", "cubeDimension": "[Store].[H1].[Store]"} ]
	    }
	  },
	  {
	    "name": "MondayDesk_DampHours", "label": "Damp hours ahead",
	    "description": "Forecast hours with humidity at or above the threshold (80% RH) at the warehouse",
	    "type": "DeepSee", "baseObject": "Location", "status": "Active",
	    "watchingThreshold": 1, "warningThreshold": 6, "issueKpi": false,
	    "deepseeKpiSpec": {
	      "namespace": "SC", "cube": "MondayDeskHumidity", "valueType": "raw",
	      "kpiMeasure": "%COUNT",
	      "kpiConditions": ["[Risk].[H1].[Risk].&[Damp]", "[Window].[H1].[Window].&[Forecast]"],
	      "kpiDimensions": [ {"name": "day", "label": "Day", "cubeDimension": "[Hour].[H1].[Day]"} ]
	    }
	  },
	  {
	    "name": "MondayDesk_Revenue", "label": "Revenue by basket",
	    "description": "Order line revenue by gift basket",
	    "type": "DeepSee", "baseObject": "SalesOrderLine", "status": "Active",
	    "issueKpi": false,
	    "deepseeKpiSpec": {
	      "namespace": "SC", "cube": "MondayDeskRevenue", "valueType": "raw",
	      "kpiMeasure": "Revenue",
	      "kpiConditions": [],
	      "kpiDimensions": [ {"name": "product", "label": "Basket", "cubeDimension": "[Product].[H1].[Product]"} ]
	    }
	  }
	]
}

/// Create or replace the KPI definitions through the SCO KPI API implementation
/// (the same code that serves POST /api/SC/scbi/v1/kpi/definitions)
ClassMethod RegisterKpis() As %Status
{
	set sc = $$$OK
	// the API implementation expects to run inside a REST request
	new %request, %response
	set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
	try {
		set iter = ..KpiDefinitions().%GetIterator()
		while iter.%GetNext(, .def) {
			if $isobject(##class(SC.Core.API.KPI.KpiApiImpl).GetKpiDefinitionByName(def.name)) {
				do ##class(SC.Core.API.KPI.KpiApiImpl).DeleteKpiDefinition(def.name)
			}
			set resp = ##class(SC.Core.API.KPI.KpiApiImpl).CreateKpiDefinition(def)
			write def.name, " -> ", $select($isobject(resp): resp.%ToJSON(), 1: resp), !
		}
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// REST API (/api/monday) and the dashboard page (/monday)
ClassMethod CreateWebApps() As %Status
{
	new $namespace
	set $namespace = "%SYS"
	set sc = $$$OK
	for app = "/api/monday", "/monday" {
		if ##class(Security.Applications).Exists(app) do ##class(Security.Applications).Delete(app)
	}
	kill props
	set props("NameSpace") = "SC", props("DispatchClass") = "MondayDesk.REST"
	set props("AutheEnabled") = 32 // password
	set props("MatchRoles") = ":%All"
	set props("Description") = "Sam's Monday Desk API"
	set sc = ##class(Security.Applications).Create("/api/monday", .props)
	if $$$ISERR(sc) quit sc
	kill props
	set props("NameSpace") = "SC", props("Path") = "/opt/monday/web/"
	set props("AutheEnabled") = 32, props("MatchRoles") = ":%All"
	set props("ServeFiles") = 1, props("CSPZENEnabled") = 0
	set props("Description") = "Sam's Monday Desk dashboard"
	set sc = ##class(Security.Applications).Create("/monday", .props)
	quit sc
}

}
