/// Small name lookups on the SCO data model, used by cubes and the REST API.
Class MondayDesk.Lookup
{

ClassMethod SupplierName(uid As %String) As %String [ SqlProc ]
{
	quit ..Name("SC_Data.Supplier", uid)
}

ClassMethod ProductName(uid As %String) As %String [ SqlProc ]
{
	quit ..Name("SC_Data.Product", uid)
}

ClassMethod CustomerName(uid As %String) As %String [ SqlProc ]
{
	quit ..Name("SC_Data.Customer", uid)
}

ClassMethod Name(table As %String, uid As %String) As %String [ Private ]
{
	if uid = "" quit "Unknown"
	if $data(%MondayDeskNames(table, uid), name) quit name
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name FROM " _ table _ " WHERE uid = ?", uid)
	set name = $select(rs.%Next(): rs.name, 1: uid)
	if name = "" set name = uid
	set %MondayDeskNames(table, uid) = name
	quit name
}

}
