using FleetOps.Domain.Entities;
namespace FleetOps.Domain.Tests;

public sealed class EquipmentReadingTests
{
    private static readonly DateTimeOffset Now = new(2026, 11, 20, 12, 0, 0, TimeSpan.Zero);
    private static EquipmentReading Reading(double temperature = 95.5, double vibration = 8.2) =>
        new(Guid.NewGuid(), temperature, vibration, Now, Now, "operator");

    [Theory]
    [InlineData(90, 7.1, 0)]
    [InlineData(90.1, 7.1, 1)]
    [InlineData(90, 7.2, 1)]
    [InlineData(95.5, 8.2, 2)]
    public void StrictThresholdsProduceOneAlertPerExceededMetric(double temperature, double vibration, int count)
    {
        var reading = Reading(temperature, vibration);
        var alerts = reading.Evaluate(90, 7.1);
        Assert.Equal(count, alerts.Count);
        Assert.Equal(count, alerts.Select(a => a.Metric).Distinct().Count());
        Assert.All(alerts, a =>
        {
            Assert.Equal(reading.Id, a.ReadingId); Assert.Equal(reading.AssetId, a.AssetId);
            Assert.Equal(Now, a.RecordedAt); Assert.True(a.ObservedValue > a.Threshold);
        });
    }

    [Theory]
    [InlineData(double.NaN, 0)] [InlineData(double.PositiveInfinity, 0)]
    [InlineData(-100.1, 0)] [InlineData(250.1, 0)]
    [InlineData(0, double.NaN)] [InlineData(0, double.NegativeInfinity)]
    [InlineData(0, -0.1)] [InlineData(0, 1000.1)]
    public void UnsupportedMeasurementsAreRejected(double temperature, double vibration) =>
        Assert.Throws<ArgumentException>(() => Reading(temperature, vibration));

    [Fact]
    public void InvalidIdentityTimesAndThresholdsAreRejected()
    {
        Assert.Throws<ArgumentException>(() => new EquipmentReading(Guid.Empty, 0, 0, Now, Now, "operator"));
        Assert.Throws<ArgumentException>(() => new EquipmentReading(Guid.NewGuid(), 0, 0, Now.AddHours(-24).AddTicks(-1), Now, "operator"));
        Assert.Throws<ArgumentException>(() => new EquipmentReading(Guid.NewGuid(), 0, 0, Now.AddMinutes(5).AddTicks(1), Now, "operator"));
        Assert.Throws<ArgumentException>(() => new EquipmentReading(Guid.NewGuid(), 0, 0, Now, Now, " "));
        Assert.Throws<ArgumentException>(() => Reading().Evaluate(double.NaN, 7));
        Assert.Throws<ArgumentException>(() => Reading().Evaluate(90, -1));
        _ = new EquipmentReading(Guid.NewGuid(), -100, 0, Now.AddHours(-24), Now, "operator");
        _ = new EquipmentReading(Guid.NewGuid(), 250, 1000, Now.AddMinutes(5), Now, "operator");
    }
}
