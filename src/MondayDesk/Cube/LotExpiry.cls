/// Warehouse inventory lots by how close they are to expiring, relative to the as-of date.
/// Source: SCO ProductInventory. Feeds the SCO Business KPI "MondayDesk_ExpiringInventory".
Class MondayDesk.Cube.LotExpiry Extends %DeepSee.CubeDefinition [ DependsOn = (MondayDesk.Config, MondayDesk.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MondayDeskLotExpiry" displayName="Monday Desk - Lot expiry"
 sourceClass="SC.Data.ProductInventory" defaultListing="Lots" disabled="false">

  <dimension name="Item" hasAll="true" allCaption="All items">
    <hierarchy name="H1">
      <level name="Item" sourceExpression="##class(MondayDesk.Lookup).ProductName(%source.productId)"/>
    </hierarchy>
  </dimension>

  <dimension name="Expiry" hasAll="true" allCaption="All lots">
    <hierarchy name="H1">
      <level name="Bucket" sourceExpression="##class(MondayDesk.Config).ExpiryBucket(%source.expirationDate)"/>
    </hierarchy>
  </dimension>

  <dimension name="Shippable" hasAll="true" allCaption="All stock">
    <hierarchy name="H1">
      <level name="Shippable" sourceExpression="$select(##class(MondayDesk.Config).ExpiryBucket(%source.expirationDate)?1(1&quot;1&quot;,1&quot;2&quot;).E:&quot;Not shippable&quot;,1:&quot;Shippable&quot;)"/>
    </hierarchy>
  </dimension>

  <measure name="Quantity" sourceProperty="quantity" aggregate="SUM" type="number" formatString="#,###"/>

  <listing name="Lots" fieldList="lotNumber AS Lot,productId AS Item,quantity AS Quantity,expirationDate AS Expires"/>
</cube>
}

}
