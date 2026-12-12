using Microsoft.EntityFrameworkCore;
using Nodra.Backend.Application.Notes;
using Nodra.Backend.Domain.Notes;
using Npgsql;
using Xunit;

namespace Nodra.Backend.Infra.Data.Postgres.IntegrationTests;

[Trait("Category", "Integration")]
[Collection("Shared PostgreSQL schema")]
public sealed class NoteProjectionRebuildIntegrationTests : IAsyncLifetime
{
    private readonly string migratorConnectionString = GetConnectionString("ALTIVY_INTEGRATION_MIGRATOR_CONNECTION_STRING");
    private readonly string runtimeConnectionString = GetConnectionString("ALTIVY_INTEGRATION_RUNTIME_CONNECTION_STRING");
    private readonly string vaultRoot = Path.Combine(Path.GetTempPath(), $"nodra-rebuild-{Guid.NewGuid():N}");
    private readonly string vaultId = $"rebuild-{Guid.NewGuid():N}"[..32];

    public async Task InitializeAsync()
    {
        _ = Directory.CreateDirectory(vaultRoot);
        await using var context = CreateContext(migratorConnectionString);
        await context.Database.MigrateAsync();
        _ = await context.Database.ExecuteSqlRawAsync(
            "GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA altivy TO altivy_runtime");
    }

    public async Task DisposeAsync()
    {
        await using var context = CreateContext(migratorConnectionString);
        _ = await context.NoteProjections.Where(record => record.VaultId == vaultId).ExecuteDeleteAsync();
        Directory.Delete(vaultRoot, true);
    }

    [Fact]
    public async Task RebuildRestoresProjectionFromVaultAndRemovesStaleEntries()
    {
        var noteStore = new FileSystemNoteStore(vaultRoot);
        _ = await noteStore.TryCreateAsync(vaultId, NotePath.Create("a.md"), "# A", CancellationToken.None);
        _ = await noteStore.TryCreateAsync(vaultId, NotePath.Create("pasta/b.md"), "# B", CancellationToken.None);
        await using (var runtimeContext = CreateContext(runtimeConnectionString))
        {
            await new PostgresNoteProjectionStore(runtimeContext).UpsertAsync(
                vaultId,
                new NoteDocument(NotePath.Create("removida.md"), "# Removida", "etag"),
                CancellationToken.None);
        }

        NoteProjectionRebuildResult result;
        await using (var runtimeContext = CreateContext(runtimeConnectionString))
        {
            var handler = new RebuildNoteProjectionCommandHandler(
                new FileSystemVaultProvisioner(vaultRoot),
                noteStore,
                new PostgresNoteProjectionStore(runtimeContext));
            result = await handler.HandleAsync(vaultId, CancellationToken.None);
        }

        Assert.Equal(new NoteProjectionRebuildResult(2, 1), result);
        await using var verification = CreateContext(migratorConnectionString);
        var projected = await verification.NoteProjections
            .Where(record => record.VaultId == vaultId)
            .OrderBy(record => record.Path)
            .Select(record => record.Path)
            .ToListAsync();
        Assert.Equal(["a.md", "pasta/b.md"], projected);
    }

    [Fact]
    public async Task RebuildKeepsProjectionWhenVaultDirectoryIsMissing()
    {
        await using (var runtimeContext = CreateContext(runtimeConnectionString))
        {
            await new PostgresNoteProjectionStore(runtimeContext).UpsertAsync(
                vaultId,
                new NoteDocument(NotePath.Create("a.md"), "# A", "etag"),
                CancellationToken.None);
        }

        await using (var runtimeContext = CreateContext(runtimeConnectionString))
        {
            var handler = new RebuildNoteProjectionCommandHandler(
                new FileSystemVaultProvisioner(vaultRoot),
                new FileSystemNoteStore(vaultRoot),
                new PostgresNoteProjectionStore(runtimeContext));
            _ = await Assert.ThrowsAsync<VaultDirectoryNotFoundException>(
                () => handler.HandleAsync(vaultId, CancellationToken.None));
        }

        await using var verification = CreateContext(migratorConnectionString);
        Assert.Equal(1, await verification.NoteProjections.CountAsync(record => record.VaultId == vaultId));
    }

    private static PostgresDbContext CreateContext(string connectionString)
    {
        var options = new DbContextOptionsBuilder<PostgresDbContext>()
            .UseNpgsql(connectionString, npgsqlOptions =>
                npgsqlOptions.MigrationsHistoryTable("__EFMigrationsHistory", "altivy"))
            .Options;
        return new PostgresDbContext(options);
    }

    private static string GetConnectionString(string variableName)
    {
        var value = Environment.GetEnvironmentVariable(variableName);
        if (string.IsNullOrWhiteSpace(value))
        {
            throw new InvalidOperationException(
                $"Inicie a plataforma central architecture-knowledge-base/platforms/identity e forneça {variableName} para o PostgreSQL principal.");
        }

        _ = new NpgsqlConnectionStringBuilder(value);
        return value;
    }
}
