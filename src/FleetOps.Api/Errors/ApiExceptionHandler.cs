using FleetOps.Domain.Exceptions;
using FleetOps.Application.Exceptions;
using FleetOps.Application.Security;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;
namespace FleetOps.Api.Errors;

public sealed class ApiExceptionHandler(IProblemDetailsService problems, ILogger<ApiExceptionHandler> logger)
    : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(HttpContext context, Exception exception, CancellationToken cancellationToken)
    {
        var status = exception switch
        {
            FleetOps.Application.Services.HealthQueueFullException => StatusCodes.Status503ServiceUnavailable,
            AccessDeniedException => StatusCodes.Status403Forbidden,
            ResourceNotFoundException => StatusCodes.Status404NotFound,
            PreconditionRequiredException => StatusCodes.Status428PreconditionRequired,
            ConcurrencyConflictException => StatusCodes.Status412PreconditionFailed,
            PersistenceConflictException => StatusCodes.Status409Conflict,
            DomainRuleException => StatusCodes.Status409Conflict,
            ArgumentException => StatusCodes.Status400BadRequest,
            _ => StatusCodes.Status500InternalServerError
        };
        if (status == 500) logger.LogError(exception, "Unhandled request failure");
        if (status == 503) context.Response.Headers.RetryAfter = "5";
        context.Response.StatusCode = status;
        await problems.WriteAsync(new ProblemDetailsContext
        {
            HttpContext = context,
            ProblemDetails = new ProblemDetails
            {
                Status = status,
                Title = status switch { 400 => "Invalid request", 403 => "Forbidden", 404 => "Resource not found", 409 => "Resource conflict", 412 => "Precondition failed", 428 => "Precondition required", 503 => "Service temporarily unavailable", _ => "An unexpected error occurred" },
                Detail = status == 500 ? null : exception.Message
            }
        });
        return true;
    }
}
