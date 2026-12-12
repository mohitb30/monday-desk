/// REST API of Sam's Monday Desk, served at /api/monday
/// <ul>
/// <li>GET  /brief                  everything the dashboard shows (KPIs, Monday list, suppliers, stock, weather)</li>
/// <li>GET  /nextlot/:item          next lot to pick for an item (id like PART004 or part of a name);
///                                  optional ?asOf=YYYY-MM-DD[ HH:MM:SS]&amp;minDays=21</li>
/// <li>GET  /kpis                   current values of the Monday Desk KPIs from the SCO KPI framework</li>
/// <li>POST /humidity/refresh       fetch the humidity forecast now (?mode=sample for the demo storm)</li>
/// <li>POST /issues/:id/close       close an SCO issue (e.g. after moving the cookies)</li>
/// <li>GET/POST /asof               read or change the as-of date (body {"asOf": "2026-12-21 08:00:00"} or "live")</li>
/// </ul>
Class MondayDesk.REST Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter HandleCorsRequest = 1;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/brief" Method="GET" Call="Brief"/>
  <Route Url="/nextlot/:item" Method="GET" Call="NextLot"/>
  <Route Url="/kpis" Method="GET" Call="Kpis"/>
  <Route Url="/humidity/refresh" Method="POST" Call="RefreshHumidity"/>
  <Route Url="/issues/:id/close" Method="POST" Call="CloseIssue"/>
  <Route Url="/asof" Method="GET" Call="GetAsOf"/>
  <Route Url="/asof" Method="POST" Call="SetAsOf"/>
</Routes>
}

ClassMethod Brief() As %Status
{
	write ##class(MondayDesk.Desk).Brief()
	quit $$$OK
}

ClassMethod NextLot(item As %String) As %Status
{
	set json = ##class(MondayDesk.Desk).NextLot($zconvert(item, "I", "URL"), $get(%request.Data("asOf", 1)), $get(%request.Data("minDays", 1)))
	set obj = {}.%FromJSON(json)
	if 'obj.found set %response.Status = ..#HTTP404NOTFOUND
	write json
	quit $$$OK
}

ClassMethod Kpis() As %Status
{
	write ##class(MondayDesk.Desk).KpiValues().%ToJSON()
	quit $$$OK
}

ClassMethod RefreshHumidity() As %Status
{
	write ##class(MondayDesk.Humidity.Feed).Run($get(%request.Data("mode", 1)))
	quit $$$OK
}

ClassMethod CloseIssue(id As %String) As %Status
{
	set issue = ##class(SC.Data.Issue).%OpenId(id)
	if '$isobject(issue) {
		set %response.Status = ..#HTTP404NOTFOUND
		write {"error": "issue not found"}.%ToJSON()
		quit $$$OK
	}
	set body = $select($isobject(%request.Content) && %request.Content.Size: {}.%FromJSON(%request.Content), 1: {})
	set issue.status = "closed"
	set issue.resolutionType = "manual"
	set issue.resolutionUser = $username
	set issue.resolutionNote = $select(body.note '= "": body.note, 1: "Handled from Sam's Monday Desk")
	set issue.closeTime = $zdatetime($ztimestamp, 3, 1)
	set sc = issue.%Save()
	if $$$ISERR(sc) quit sc
	write {"closed": (issue.uid)}.%ToJSON()
	quit $$$OK
}

ClassMethod GetAsOf() As %Status
{
	write {"asOf": (##class(MondayDesk.Config).AsOf()), "mode": ($get(^MondayDesk("asOf"), "default"))}.%ToJSON()
	quit $$$OK
}

ClassMethod SetAsOf() As %Status
{
	set value = $get(%request.Data("asOf", 1))
	if (value = "") && $isobject(%request.Content) && %request.Content.Size {
		set value = {}.%FromJSON(%request.Content).asOf
	}
	if (value '= "") && (value '= "live") && (value '= "default") {
		if $length(value) = 10 set value = value _ " 08:00:00"
		if $zdatetimeh(value, 3, , , , , , , , "") = "" {
			set %response.Status = ..#HTTP400BADREQUEST
			write {"error": "asOf must look like 2026-12-21 or 2026-12-21 08:00:00"}.%ToJSON()
			quit $$$OK
		}
	}
	if value = "default" set value = ""
	set sc = ##class(MondayDesk.Config).SetAsOf(value)
	if $$$ISERR(sc) quit sc
	quit ..GetAsOf()
}

}
