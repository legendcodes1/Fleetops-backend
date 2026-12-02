namespace FleetOps.Api.Health;

public sealed class HealthReadingOptions
{
    public int Capacity { get; set; } = 500;
    public double TemperatureThreshold { get; set; } = 90;
    public double VibrationThreshold { get; set; } = 7.1;
    public int RetryCount { get; set; } = 2;
    public int RequestsPerMinute { get; set; } = 60;
}
