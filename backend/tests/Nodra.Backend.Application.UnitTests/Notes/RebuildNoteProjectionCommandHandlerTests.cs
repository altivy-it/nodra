using Nodra.Backend.Application.Notes;
using Nodra.Backend.Application.Vaults;
using Nodra.Backend.Domain.Notes;
using Xunit;

namespace Nodra.Backend.Application.UnitTests.Notes;

[Trait("Category", "Unit")]
public sealed class RebuildNoteProjectionCommandHandlerTests
{
    [Fact]
    public async Task HandleProjectsEveryCanonicalNoteAndRemovesStaleProjections()
    {
        var noteStore = new StubNoteStore(Note("a.md"), Note("b.md"));
        var projectionStore = new RecordingProjectionStore("a.md", "gone.md");
        var handler = new RebuildNoteProjectionCommandHandler(new StubVaultFileSystem(exists: true), noteStore, projectionStore);

        var result = await handler.HandleAsync("lab-0001", CancellationToken.None);

        Assert.Equal(new NoteProjectionRebuildResult(2, 1), result);
        Assert.Equal(["a.md", "b.md"], projectionStore.Projected);
        Assert.Equal(["gone.md"], projectionStore.Deleted);
    }

    [Fact]
    public async Task HandlePreservesProjectionOfNoteCreatedDuringRebuild()
    {
        var noteStore = new StubNoteStore(Note("a.md"));
        var projectionStore = new RecordingProjectionStore("late.md");
        _ = noteStore.CreatedAfterListing.Add("late.md");
        var handler = new RebuildNoteProjectionCommandHandler(new StubVaultFileSystem(exists: true), noteStore, projectionStore);

        var result = await handler.HandleAsync("lab-0001", CancellationToken.None);

        Assert.Equal(0, result.Removed);
        Assert.Empty(projectionStore.Deleted);
    }

    [Fact]
    public async Task HandleFailsWithoutTouchingProjectionWhenVaultDirectoryIsMissing()
    {
        var projectionStore = new RecordingProjectionStore("a.md");
        var handler = new RebuildNoteProjectionCommandHandler(
            new StubVaultFileSystem(exists: false),
            new StubNoteStore(),
            projectionStore);

        _ = await Assert.ThrowsAsync<VaultDirectoryNotFoundException>(
            () => handler.HandleAsync("lab-0001", CancellationToken.None));

        Assert.Empty(projectionStore.Projected);
        Assert.Empty(projectionStore.Deleted);
    }

    private static NoteDocument Note(string path) => new(NotePath.Create(path), "# Nota", path);

    private sealed class RecordingProjectionStore(params string[] existing) : INoteProjectionStore
    {
        private readonly SortedSet<string> paths = new(existing, StringComparer.Ordinal);

        public List<string> Projected { get; } = [];

        public List<string> Deleted { get; } = [];

        public Task UpsertAsync(string vaultId, NoteDocument note, CancellationToken cancellationToken)
        {
            Projected.Add(note.Path.Value);
            _ = paths.Add(note.Path.Value);
            return Task.CompletedTask;
        }

        public Task DeleteAsync(string vaultId, NotePath path, CancellationToken cancellationToken)
        {
            Deleted.Add(path.Value);
            _ = paths.Remove(path.Value);
            return Task.CompletedTask;
        }

        public Task<IReadOnlyList<string>> ListPathsAsync(string vaultId, CancellationToken cancellationToken) =>
            Task.FromResult<IReadOnlyList<string>>([.. paths]);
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

    private sealed class StubNoteStore(params NoteDocument[] notes) : INoteStore
    {
        public HashSet<string> CreatedAfterListing { get; } = new(StringComparer.Ordinal);

        public Task<IReadOnlyList<NoteDocument>> ListAsync(string vaultId, CancellationToken cancellationToken) =>
            Task.FromResult<IReadOnlyList<NoteDocument>>(notes);

        public Task<NoteDocument?> FindAsync(string vaultId, NotePath path, CancellationToken cancellationToken) =>
            Task.FromResult(CreatedAfterListing.Contains(path.Value) ? Note(path.Value) : null);

        public Task<bool> TryCreateAsync(string vaultId, NotePath path, string content, CancellationToken cancellationToken) =>
            Task.FromResult(false);

        public Task<NoteWriteResult> UpdateAsync(string vaultId, NotePath path, string content, string expectedETag, CancellationToken cancellationToken) =>
            Task.FromResult(NoteWriteResult.NotFound);

        public Task<NoteWriteResult> DeleteAsync(string vaultId, NotePath path, string expectedETag, CancellationToken cancellationToken) =>
            Task.FromResult(NoteWriteResult.NotFound);

        public Task<NoteMoveResult> MoveAsync(string vaultId, NotePath source, NotePath destination, string expectedETag, CancellationToken cancellationToken) =>
            Task.FromResult(NoteMoveResult.NotFound);
    }
}
