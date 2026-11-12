using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace MusicAntiBlur.Api.Data.Migrations
{
    /// <inheritdoc />
    public partial class UserAvatar : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "avatar_color",
                table: "users",
                type: "character varying(7)",
                maxLength: 7,
                nullable: false,
                defaultValue: "#1565C0");

            migrationBuilder.AddColumn<string>(
                name: "avatar_object_key",
                table: "users",
                type: "text",
                nullable: true);

            // Существующим пользователям — случайный цвет из палитры (AvatarPalette).
            migrationBuilder.Sql(
                "UPDATE users SET avatar_color = (ARRAY['#C62828','#AD1457','#6A1B9A','#4527A0','#283593'," +
                "'#1565C0','#00695C','#2E7D32','#BF360C','#455A64'])[1 + floor(random() * 10)::int];");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "avatar_color",
                table: "users");

            migrationBuilder.DropColumn(
                name: "avatar_object_key",
                table: "users");
        }
    }
}
