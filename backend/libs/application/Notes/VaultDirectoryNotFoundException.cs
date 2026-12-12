namespace Nodra.Backend.Application.Notes;

/// <summary>
/// Indica que o diretório canônico do vault não está disponível.
/// </summary>
public sealed class VaultDirectoryNotFoundException : Exception
{
    /// <summary>Inicializa a exceção sem identificar o vault.</summary>
    public VaultDirectoryNotFoundException()
        : base("O diretório do vault não está disponível.")
    {
    }

    /// <summary>Inicializa a exceção com uma mensagem específica.</summary>
    /// <param name="message">Mensagem que descreve o erro.</param>
    public VaultDirectoryNotFoundException(string message)
        : base(message)
    {
    }

    /// <summary>Inicializa a exceção com uma mensagem específica e a causa técnica.</summary>
    /// <param name="message">Mensagem que descreve o erro.</param>
    /// <param name="innerException">Exceção que causou o erro atual.</param>
    public VaultDirectoryNotFoundException(string message, Exception innerException)
        : base(message, innerException)
    {
    }

    /// <summary>Identificador do vault indisponível, quando conhecido.</summary>
    public string? VaultId { get; private init; }

    /// <summary>Cria a exceção para um vault específico.</summary>
    /// <param name="vaultId">Identificador do vault indisponível.</param>
    /// <returns>A exceção.</returns>
    public static VaultDirectoryNotFoundException ForVault(string vaultId) =>
        new($"O diretório do vault '{vaultId}' não está disponível.") { VaultId = vaultId };
}
