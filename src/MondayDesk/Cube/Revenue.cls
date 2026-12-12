/// Revenue by gift basket from store order lines.
/// Source: SCO SalesOrderLine. Feeds the SCO Business KPI "MondayDesk_Revenue".
Class MondayDesk.Cube.Revenue Extends %DeepSee.CubeDefinition [ DependsOn = MondayDesk.Lookup ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MondayDeskRevenue" displayName="Monday Desk - Revenue"
 sourceClass="SC.Data.SalesOrderLine" disabled="false">

  <dimension name="Product" hasAll="true" allCaption="All baskets">
    <hierarchy name="H1">
      <level name="Product" sourceExpression="##class(MondayDesk.Lookup).ProductName(%source.productId)"/>
    </hierarchy>
  </dimension>

  <measure name="Revenue" sourceProperty="value" aggregate="SUM" type="number" formatString="$#,###"/>
  <measure name="Units" sourceProperty="quantity" aggregate="SUM" type="number" formatString="#,###"/>
</cube>
}

}
