/// Store (sales) orders and whether they are past their committed ship date.
/// Source: SCO SalesOrder. Feeds the SCO Business KPI "MondayDesk_LateStoreOrders".
Class MondayDesk.Cube.StoreOrders Extends %DeepSee.CubeDefinition [ DependsOn = (MondayDesk.Config, MondayDesk.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MondayDeskStoreOrders" displayName="Monday Desk - Store orders"
 sourceClass="SC.Data.SalesOrder" defaultListing="Orders" disabled="false">

  <dimension name="Store" hasAll="true" allCaption="All stores">
    <hierarchy name="H1">
      <level name="Store" sourceExpression="##class(MondayDesk.Lookup).CustomerName(%source.customerId)"/>
    </hierarchy>
  </dimension>

  <dimension name="Lateness" hasAll="true" allCaption="All orders">
    <hierarchy name="H1">
      <level name="Lateness" sourceExpression="##class(MondayDesk.Config).OrderLateness(%source.orderStatus,%source.committedShipDate)"/>
    </hierarchy>
  </dimension>

  <dimension name="Status" hasAll="true" allCaption="All statuses">
    <hierarchy name="H1">
      <level name="Status" sourceProperty="orderStatus"/>
    </hierarchy>
  </dimension>

  <measure name="OrderValue" displayName="Order value" sourceProperty="orderValue" aggregate="SUM" type="number" formatString="$#,###"/>

  <listing name="Orders" fieldList="uid AS OrderId,customerId AS Store,orderStatus AS Status,committedShipDate AS CommittedShip,orderValue AS Value"/>
</cube>
}

}
