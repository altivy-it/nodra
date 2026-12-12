using Microsoft.Extensions.DependencyInjection;
using Nodra.Backend.Application.Notes;
using Nodra.Backend.Application.Vaults;
using Nodra.Backend.Domain.Notes;
using Nodra.Notes.Worker.Notes;
using Xunit;

namespace Nodra.Notes.Worker.UnitTests.Notes;

[Trait("Category", "Unit")]
public sealed class RebuildProjectionCommandTests
{
    [Fact]
    public void ParseIgnoresNormalWorkerArguments()
    {
        Assert.False(RebuildProjectionCommand.Parse([]).IsRequested);
        Assert.False(RebuildProjectionCommand.Parse(["--environment", "Production"]).IsRequested);
    }

    [Theory]
    [InlineData("")]
    [InlineData("rebuild-projection Lab")]
    [InlineData("rebuild-projection ../etc")]
    [InlineData("rebuild-projection lab-0001 extra")]
    public void ParseRejectsInvalidArguments(string arguments) =>
        Assert.True(RebuildProjectionCommand.Parse(["rebuild-projection", .. arguments.Split(' ', StringSplitOptions.RemoveEmptyEntries).Skip(1)]).IsInvalid);

    [Fact]
    public void ParseAcceptsValidVaultId() =>
        Assert.Equal("lab-0001", RebuildProjectionCommand.Parse(["rebuild-projection", "lab-0001"]).VaultId);

    [Fact]
    public async Task RunReportsCountsAndSucceeds()
    {
        using var services = CreateServices(vaultExists: true);
        using var output = new StringWriter();
        using var error = new StringWriter();

        var exitCode = await RebuildProjectionCommand.RunAsync(services, "lab-0001", output, error, CancellationToken.None);

        Assert.Equal(0, exitCode);
        Assert.Equal("Projeção reconstruída: vault=lab-0001 notas=1 removidas=1", output.ToString().Trim());
        Assert.Empty(error.ToString());
    }

    [Fact]
    public async Task RunFailsWithDedicatedExitCodeWhenVaultIsMissing()
    {
        using var services = CreateServices(vaultExists: false);
        using var output = new StringWriter();
        using var error = new StringWriter();

        var exitCode = await RebuildProjectionCommand.RunAsync(services, "lab-0001", output, error, CancellationToken.None);

        Assert.Equal(RebuildProjectionCommand.VaultUnavailableExitCode, exitCode);
        Assert.Contains("lab-0001", error.ToString(), StringComparison.Ordinal);
        Assert.Empty(output.ToString());
    }

    [Fact]
    public async Task RunHidesExceptionDetailsOnUnexpectedFailure()
    {
        using var services = CreateServices(vaultExists: true, failingProjection: true);
        using var output = new StringWriter();
        using var error = new StringWriter();

        var exitCode = await RebuildProjectionCommand.RunAsync(services, "lab-0001", output, error, CancellationToken.None);

        Assert.Equal(RebuildProjectionCommand.UnexpectedFailureExitCode, exitCode);
        Assert.Contains("IOException", error.ToString(), StringComparison.Ordinal);
        Assert.DoesNotContain("segredo", error.ToString(), StringComparison.Ordinal);
    }

    private static ServiceProvider CreateServices(bool vaultExists, bool failingProjection = false)
    {
        var services = new ServiceCollection();
        _ = services.AddSingleton<IVaultFileSystemProvisioner>(new StubVaultFileSystem(vaultExists));
        _ = services.AddSingleton<INoteStore, StubNoteStore>();
        _ = services.AddSingleton<INoteProjectionStore>(new StubProjectionStore(failingProjection));
        _ = services.AddScoped<RebuildNoteProjectionCommandHandler>();
        return services.BuildServiceProvider();
    }

    private sealed class StubVaultFileSystem(bool exists) : IVaultFileSystemProvisioner
    {
        public Task ProvisionAsync(string vaultId, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public Task<bool> ExistsAsync(string vaultId, CancellationToken cancellationToken) =>
            Task.FromResult(exists);

        public Task<IReadOnlyList<string>> ListVaultIdsAsync(CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public Task<bool> QuarantineAsync(string vaultId, DateTimeOffset detectedAt, CancellationToken cancellationToken) =>
            throw new NotSupportedException();
    }

    private sealed class StubNoteStore : INoteStore
    {
        public Task<IReadOnlyList<NoteDocument>> ListAsync(string vaultId, CancellationToken cancellationToken) =>
            Task.FromResult<IReadOnlyList<NoteDocument>>([new NoteDocument(NotePath.Create("a.md"), "# A", "a")]);

        public Task<NoteDocument?> FindAsync(string vaultId, NotePath path, CancellationToken cancellationToken) =>
            Task.FromResult<NoteDocument?>(null);

        public Task<bool> TryCreateAsync(string vaultId, NotePath path, string content, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public Task<NoteWriteResult> UpdateAsync(string vaultId, NotePath path, string content, string expectedETag, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public Task<NoteWriteResult> DeleteAsync(string vaultId, NotePath path, string expectedETag, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public Task<NoteMoveResult> MoveAsync(string vaultId, NotePath source, NotePath destination, string expectedETag, CancellationToken cancellationToken) =>
            throw new NotSupportedException();
    }

    private sealed class StubProjectionStore(bool failing) : INoteProjectionStore
    {
        public Task UpsertAsync(string vaultId, NoteDocument note, CancellationToken cancellationToken) =>
            failing ? throw new IOException("conteúdo segredo da nota") : Task.CompletedTask;

        public Task DeleteAsync(string vaultId, NotePath path, CancellationToken cancellationToken) =>
            Task.CompletedTask;

        public Task<IReadOnlyList<string>> ListPathsAsync(string vaultId, CancellationToken cancellationToken) =>
            Task.FromResult<IReadOnlyList<string>>(["a.md", "stale.md"]);
    }
}
