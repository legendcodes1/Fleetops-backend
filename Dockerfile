FROM mcr.microsoft.com/dotnet/sdk:10.0@sha256:bef136a371963aaa46ec97882845ef6f54dec15728bb4b128b1c2a400ffbc9b4 AS build
WORKDIR /workspace
COPY src ./src
RUN dotnet publish src/FleetOps.Api/FleetOps.Api.csproj -c Release -o /out /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:10.0@sha256:12b1135f5f8b3c0a214f2a680ff2033dff4f684f445d6c697d9524ceeb303586 AS runtime
WORKDIR /app
ENV ASPNETCORE_HTTP_PORTS=8080 ASPNETCORE_ENVIRONMENT=Production DataProtection__KeysPath=/keys
RUN mkdir /keys && chown app:app /keys
COPY --from=build /out .
USER app
EXPOSE 8080
ENTRYPOINT ["dotnet", "FleetOps.Api.dll"]
