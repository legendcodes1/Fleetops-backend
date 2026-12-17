FROM mcr.microsoft.com/dotnet/sdk:10.0.405@sha256:8e275ae10c1e25bad09a33afd15ae38a96fb8c7b7183b3a158a35d58e4dd46da AS build
WORKDIR /workspace
COPY Directory.Build.props NuGet.Config ./
COPY src ./src
RUN dotnet publish src/FleetOps.Api/FleetOps.Api.csproj -c Release -o /out /p:UseAppHost=false -p:FleetOpsSecurityGate=true

FROM mcr.microsoft.com/dotnet/aspnet:10.0.16@sha256:70aed2775011f119f2f2cca25a498b252db7bd67e6a683fd2b76ac729c21e784 AS runtime
WORKDIR /app
ENV ASPNETCORE_HTTP_PORTS=8080 ASPNETCORE_ENVIRONMENT=Production DataProtection__KeysPath=/keys
RUN mkdir /keys && chown app:app /keys
COPY --from=build /out .
USER app
EXPOSE 8080
ENTRYPOINT ["dotnet", "FleetOps.Api.dll"]
