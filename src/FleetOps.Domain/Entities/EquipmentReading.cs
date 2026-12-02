using FleetOps.Domain.Validation;

namespace FleetOps.Domain.Entities;

public enum HealthMetric { Temperature, Vibration }

public sealed class EquipmentReading
{
    public Guid Id { get; private set; }
    public Guid AssetId { get; private set; }
    public double Temperature { get; private set; }
    public double Vibration { get; private set; }
    public DateTimeOffset RecordedAt { get; private set; }
    public DateTimeOffset SubmittedAt { get; private set; }
    public string SubmittedBy { get; private set; }

    public EquipmentReading(Guid assetId, double temperature, double vibration, DateTimeOffset recordedAt,
        DateTimeOffset submittedAt, string submittedBy)
    {
        if (assetId == Guid.Empty) throw new ArgumentException("AssetId is required.");
        if (!double.IsFinite(temperature) || temperature is < -100 or > 250)
            throw new ArgumentException("Temperature must be finite and between -100 and 250 Celsius.");
        if (!double.IsFinite(vibration) || vibration is < 0 or > 1000)
            throw new ArgumentException("Vibration must be finite and between 0 and 1000 mm/s.");
        if (recordedAt < submittedAt.AddHours(-24) || recordedAt > submittedAt.AddMinutes(5))
            throw new ArgumentException("RecordedAt must be within the previous 24 hours or next 5 minutes.");
        SubmittedBy = Guard.Text(submittedBy, 200, nameof(submittedBy));
        Id = Guid.NewGuid(); AssetId = assetId; Temperature = temperature; Vibration = vibration;
        RecordedAt = recordedAt; SubmittedAt = submittedAt;
    }

    public IReadOnlyList<EquipmentAlert> Evaluate(double temperatureThreshold, double vibrationThreshold)
    {
        if (!double.IsFinite(temperatureThreshold) || temperatureThreshold is < -100 or > 250 ||
            !double.IsFinite(vibrationThreshold) || vibrationThreshold is < 0 or > 1000)
            throw new ArgumentException("Health thresholds are outside supported measurement ranges.");
        var alerts = new List<EquipmentAlert>();
        if (Temperature > temperatureThreshold)
            alerts.Add(new EquipmentAlert(this, HealthMetric.Temperature, Temperature, temperatureThreshold));
        if (Vibration > vibrationThreshold)
            alerts.Add(new EquipmentAlert(this, HealthMetric.Vibration, Vibration, vibrationThreshold));
        return alerts;
    }
}

public sealed class EquipmentAlert
{
    private EquipmentAlert() { }
    internal EquipmentAlert(EquipmentReading reading, HealthMetric metric, double observedValue, double threshold)
    {
        Id = Guid.NewGuid(); ReadingId = reading.Id; AssetId = reading.AssetId;
        Metric = metric; ObservedValue = observedValue; Threshold = threshold; RecordedAt = reading.RecordedAt;
    }
    public Guid Id { get; private set; }
    public Guid ReadingId { get; private set; }
    public Guid AssetId { get; private set; }
    public HealthMetric Metric { get; private set; }
    public double ObservedValue { get; private set; }
    public double Threshold { get; private set; }
    public DateTimeOffset RecordedAt { get; private set; }
}
