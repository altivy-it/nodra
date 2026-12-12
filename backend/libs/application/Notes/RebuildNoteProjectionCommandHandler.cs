using Nodra.Backend.Application.Vaults;
using Nodra.Backend.Domain.Notes;

namespace Nodra.Backend.Application.Notes;

/// <summary>
/// Reconstrói a projeção de metadados usando o filesystem como fonte canônica.
/// </summary>
public sealed class RebuildNoteProjectionCommandHandler(
    IVaultFileSystemProvisioner vaultFileSystem,
    INoteStore noteStore,
    INoteProjectionStore projectionStore)
{
    /// <summary>
    /// Projeta novamente todas as notas atuais do vault e remove projeções sem arquivo.
    /// </summary>
    /// <exception cref="VaultDirectoryNotFoundException">Quando o diretório do vault não existe.</exception>
    public async Task<NoteProjectionRebuildResult> HandleAsync(string vaultId, CancellationToken cancellationToken)
    {
        // Um vault desmontado listaria zero notas e apagaria toda a projeção.
        if (!await vaultFileSystem.ExistsAsync(vaultId, cancellationToken))
        {
            throw VaultDirectoryNotFoundException.ForVault(vaultId);
        }

        var notes = await noteStore.ListAsync(vaultId, cancellationToken);
        foreach (var note in notes)
        {
            await projectionStore.UpsertAsync(vaultId, note, cancellationToken);
        }

        var canonicalPaths = notes.Select(note => note.Path.Value).ToHashSet(StringComparer.Ordinal);
        var projectedPaths = await projectionStore.ListPathsAsync(vaultId, cancellationToken);
        var removed = 0;
        foreach (var projectedPath in projectedPaths)
        {
            if (canonicalPaths.Contains(projectedPath))
            {
                continue;
            }

            var path = NotePath.Create(projectedPath);
            // Reconfirma no disco para preservar notas criadas durante a reconstrução.
            if (await noteStore.FindAsync(vaultId, path, cancellationToken) is not null)
            {
                continue;
            }

            await projectionStore.DeleteAsync(vaultId, path, cancellationToken);
            removed++;
        }

        return new NoteProjectionRebuildResult(notes.Count, removed);
    }
}
