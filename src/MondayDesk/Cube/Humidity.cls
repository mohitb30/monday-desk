/// Hourly humidity forecast for the warehouse. Feeds the SCO Business KPI "MondayDesk_DampHours".
Class MondayDesk.Cube.Humidity Extends %DeepSee.CubeDefinition [ DependsOn = (MondayDesk.Humidity.Reading, MondayDesk.Config) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MondayDeskHumidity" displayName="Monday Desk - Warehouse humidity"
 sourceClass="MondayDesk.Humidity.Reading" disabled="false">

  <dimension name="Risk" hasAll="true" allCaption="All hours">
    <hierarchy name="H1">
      <level name="Risk" sourceExpression="$select(%source.relativeHumidity&gt;=##class(MondayDesk.Config).HumidityThreshold():&quot;Damp&quot;,1:&quot;OK&quot;)"/>
    </hierarchy>
  </dimension>

  <dimension name="Window" hasAll="true" allCaption="All hours">
    <hierarchy name="H1">
      <level name="Window" sourceExpression="$select($zdatetimeh(%source.readingTime,3)]$h:&quot;Forecast&quot;,1:&quot;Past&quot;)"/>
    </hierarchy>
  </dimension>

  <dimension name="Hour" type="time" sourceProperty="readingTime" hasAll="true">
    <hierarchy name="H1">
      <level name="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>

  <measure name="PeakRH" displayName="Peak humidity" sourceProperty="relativeHumidity" aggregate="MAX" type="number"/>
  <measure name="AvgRH" displayName="Average humidity" sourceProperty="relativeHumidity" aggregate="AVG" type="number" formatString="#"/>
</cube>
}

}
