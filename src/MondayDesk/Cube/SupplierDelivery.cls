/// Inbound supplier shipments: did they arrive by the date the supplier committed to?
/// Source: SCO SupplyShipment. Feeds the SCO Business KPI "MondayDesk_SupplierOnTime".
Class MondayDesk.Cube.SupplierDelivery Extends %DeepSee.CubeDefinition [ DependsOn = (MondayDesk.Config, MondayDesk.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MondayDeskSupplierDelivery" displayName="Monday Desk - Supplier deliveries"
 sourceClass="SC.Data.SupplyShipment" defaultListing="Shipments" disabled="false">

  <dimension name="Supplier" hasAll="true" allCaption="All suppliers">
    <hierarchy name="H1">
      <level name="Supplier" sourceExpression="##class(MondayDesk.Lookup).SupplierName(%source.supplierId)"/>
    </hierarchy>
  </dimension>

  <dimension name="Delivered" hasAll="true" allCaption="All shipments">
    <hierarchy name="H1">
      <level name="Delivered" sourceExpression="$select(%source.deliveredDateTime'=&quot;&quot;:&quot;Delivered&quot;,1:&quot;In transit&quot;)"/>
    </hierarchy>
  </dimension>

  <dimension name="Outcome" hasAll="true" allCaption="All outcomes">
    <hierarchy name="H1">
      <level name="Outcome" sourceExpression="##class(MondayDesk.Config).DeliveryOutcome(%source.deliveredDateTime,%source.committedTimeOfArrival,%source.estimatedTimeOfArrival)"/>
    </hierarchy>
  </dimension>

  <dimension name="Carrier" hasAll="true" allCaption="All carriers">
    <hierarchy name="H1">
      <level name="Carrier" sourceProperty="carrierId"/>
    </hierarchy>
  </dimension>

  <dimension name="CommittedDate" type="time" sourceExpression="%source.committedTimeOfArrival" hasAll="true">
    <hierarchy name="H1">
      <level name="Week" timeFunction="WeekYear"/>
      <level name="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>

  <measure name="DaysLate" displayName="Days late" sourceExpression="##class(MondayDesk.Config).DaysLate(%source.deliveredDateTime,%source.committedTimeOfArrival)" aggregate="AVG" type="number" formatString="#.#"/>

  <listing name="Shipments" fieldList="uid AS Shipment,supplierId AS Supplier,status AS Status,committedTimeOfArrival AS Committed,estimatedTimeOfArrival AS ETA,deliveredDateTime AS Delivered"/>
</cube>
}

}
