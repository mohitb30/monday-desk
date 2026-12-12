/// One hour of the humidity forecast for the warehouse, as ingested by the weather feed.
Class MondayDesk.Humidity.Reading Extends %Persistent
{

Property locationId As %String(MAXLEN = 64);

/// Forecast hour, local time of the warehouse (ODBC timestamp)
Property readingTime As %TimeStamp;

/// Relative humidity in percent, 2 m above ground
Property relativeHumidity As %Numeric(SCALE = 0);

Property temperatureC As %Numeric(SCALE = 1);

/// open-meteo, or sample when the demo forecast was used
Property source As %String(MAXLEN = 32);

Property fetchedAt As %TimeStamp;

Index TimeIdx On (locationId, readingTime);

Storage Default
{
<Data name="ReadingDefaultData">
<Value name="1">
<Value>%%CLASSNAME</Value>
</Value>
<Value name="2">
<Value>locationId</Value>
</Value>
<Value name="3">
<Value>readingTime</Value>
</Value>
<Value name="4">
<Value>relativeHumidity</Value>
</Value>
<Value name="5">
<Value>temperatureC</Value>
</Value>
<Value name="6">
<Value>source</Value>
</Value>
<Value name="7">
<Value>fetchedAt</Value>
</Value>
</Data>
<DataLocation>^MondayDesk.Humidity.ReadingD</DataLocation>
<DefaultData>ReadingDefaultData</DefaultData>
<IdLocation>^MondayDesk.Humidity.ReadingD</IdLocation>
<IndexLocation>^MondayDesk.Humidity.ReadingI</IndexLocation>
<StreamLocation>^MondayDesk.Humidity.ReadingS</StreamLocation>
<Type>%Storage.Persistent</Type>
}

}
