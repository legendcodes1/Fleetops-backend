using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace FleetOps.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class AddEquipmentHealth : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "EquipmentReadings",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    AssetId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    Temperature = table.Column<double>(type: "float", nullable: false),
                    Vibration = table.Column<double>(type: "float", nullable: false),
                    RecordedAt = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false),
                    SubmittedAt = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false),
                    SubmittedBy = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_EquipmentReadings", x => x.Id);
                    table.CheckConstraint("CK_EquipmentReadings_Temperature", "[Temperature] >= -100 AND [Temperature] <= 250");
                    table.CheckConstraint("CK_EquipmentReadings_Vibration", "[Vibration] >= 0 AND [Vibration] <= 1000");
                    table.ForeignKey(
                        name: "FK_EquipmentReadings_Assets_AssetId",
                        column: x => x.AssetId,
                        principalTable: "Assets",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "EquipmentAlerts",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    ReadingId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    AssetId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    Metric = table.Column<int>(type: "int", nullable: false),
                    ObservedValue = table.Column<double>(type: "float", nullable: false),
                    Threshold = table.Column<double>(type: "float", nullable: false),
                    RecordedAt = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_EquipmentAlerts", x => x.Id);
                    table.CheckConstraint("CK_EquipmentAlerts_Metric", "[Metric] IN (0,1)");
                    table.CheckConstraint("CK_EquipmentAlerts_Threshold", "[ObservedValue] > [Threshold]");
                    table.ForeignKey(
                        name: "FK_EquipmentAlerts_Assets_AssetId",
                        column: x => x.AssetId,
                        principalTable: "Assets",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_EquipmentAlerts_EquipmentReadings_ReadingId",
                        column: x => x.ReadingId,
                        principalTable: "EquipmentReadings",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_EquipmentAlerts_AssetId_RecordedAt_Id",
                table: "EquipmentAlerts",
                columns: new[] { "AssetId", "RecordedAt", "Id" },
                descending: new[] { false, true, false });

            migrationBuilder.CreateIndex(
                name: "IX_EquipmentAlerts_ReadingId_Metric",
                table: "EquipmentAlerts",
                columns: new[] { "ReadingId", "Metric" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_EquipmentAlerts_RecordedAt_Id",
                table: "EquipmentAlerts",
                columns: new[] { "RecordedAt", "Id" },
                descending: new[] { true, false });

            migrationBuilder.CreateIndex(
                name: "IX_EquipmentReadings_AssetId_RecordedAt_Id",
                table: "EquipmentReadings",
                columns: new[] { "AssetId", "RecordedAt", "Id" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "EquipmentAlerts");

            migrationBuilder.DropTable(
                name: "EquipmentReadings");
        }
    }
}
