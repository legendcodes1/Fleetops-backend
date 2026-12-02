using FleetOps.Api.Security;
using FleetOps.Application.Models;
using FleetOps.Application.Services;
using FleetOps.Domain.Entities;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace FleetOps.Api.Controllers;

public sealed record SubmitHealthReadingRequest(
    [property: System.Text.Json.Serialization.JsonRequired] Guid AssetId,
    [property: System.Text.Json.Serialization.JsonRequired] double Temperature,
    [property: System.Text.Json.Serialization.JsonRequired] double Vibration,
    [property: System.Text.Json.Serialization.JsonRequired] DateTimeOffset RecordedAt);

[ApiController, Route("api/health-readings"), Authorize(Policy = Policies.Staff)]
public sealed class HealthReadingsController(HealthReadingService readings) : ControllerBase
{
    [HttpPost, Authorize(Policy = Policies.Operations), EnableRateLimiting("health-readings")]
    [ProducesResponseType(202), ProducesResponseType(503), ProducesResponseType(429)]
    public async Task<IActionResult> Submit(SubmitHealthReadingRequest request, CancellationToken token)
    {
        var id = await readings.SubmitAsync(request.AssetId, request.Temperature, request.Vibration, request.RecordedAt, token);
        return AcceptedAtAction(nameof(Get), new { id }, new { id, status = "Queued", durable = false });
    }
    [HttpGet("{id:guid}")]
    public async Task<ActionResult<EquipmentReading>> Get(Guid id, CancellationToken token) => Ok(await readings.GetAsync(id, token));
}

[ApiController, Route("api/equipment-alerts"), Authorize(Policy = Policies.Staff)]
public sealed class EquipmentAlertsController(HealthReadingService readings) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<PagedResult<EquipmentAlert>>> List(CancellationToken token,
        [FromQuery] Guid? assetId = null, [FromQuery] int page = 1, [FromQuery] int pageSize = 20) =>
        Ok(await readings.ListAlertsAsync(assetId, page, pageSize, token));
}
