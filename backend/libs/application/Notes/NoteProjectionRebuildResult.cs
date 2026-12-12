namespace Nodra.Backend.Application.Notes;

/// <summary>
/// Contagens agregadas de uma reconstrução de projeção.
/// </summary>
/// <param name="Projected">Notas canônicas projetadas.</param>
/// <param name="Removed">Projeções obsoletas removidas.</param>
public sealed record NoteProjectionRebuildResult(int Projected, int Removed);
