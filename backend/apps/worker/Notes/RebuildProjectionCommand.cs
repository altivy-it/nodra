using Microsoft.Extensions.DependencyInjection;
using Nodra.Backend.Application.Notes;

namespace Nodra.Notes.Worker.Notes;

/// <summary>
/// Comando operacional one-shot que reconstrói a projeção de notas de um vault.
/// </summary>
public static class RebuildProjectionCommand
{
    /// <summary>Nome do comando na linha de comando do worker.</summary>
    public const string Name = "rebuild-projection";

    /// <summary>Texto de uso exibido em argumentos inválidos.</summary>
    public const string Usage = "Uso: Nodra.Notes.Worker rebuild-projection <vaultId>";

    /// <summary>Código de saída para argumentos inválidos.</summary>
    public const int InvalidArgumentsExitCode = 2;

    /// <summary>Código de saída quando o diretório do vault não está disponível.</summary>
    public const int VaultUnavailableExitCode = 3;

    /// <summary>Código de saída para falha inesperada.</summary>
    public const int UnexpectedFailureExitCode = 1;

    /// <summary>
    /// Interpreta os argumentos do processo.
    /// </summary>
    /// <param name="args">Argumentos recebidos pelo worker.</param>
    /// <returns>O resultado da interpretação.</returns>
    public static RebuildProjectionInvocation Parse(IReadOnlyList<string> args)
    {
        ArgumentNullException.ThrowIfNull(args);
        if (args.Count == 0 || !string.Equals(args[0], Name, StringComparison.Ordinal))
        {
            return RebuildProjectionInvocation.NotRequested;
        }

        return args.Count == 2 && IsValidVaultId(args[1])
            ? RebuildProjectionInvocation.For(args[1])
            : RebuildProjectionInvocation.Invalid;
    }

    /// <summary>
    /// Executa a reconstrução em um escopo de serviços do worker já composto.
    /// </summary>
    /// <param name="services">Provedor de serviços do host não iniciado.</param>
    /// <param name="vaultId">Vault a reconstruir.</param>
    /// <param name="output">Saída padrão.</param>
    /// <param name="error">Saída de erro.</param>
    /// <param name="cancellationToken">Token de cancelamento.</param>
    /// <returns>Código de saída do processo.</returns>
    public static async Task<int> RunAsync(
        IServiceProvider services,
        string vaultId,
        TextWriter output,
        TextWriter error,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(output);
        ArgumentNullException.ThrowIfNull(error);

        await using var scope = services.CreateAsyncScope();
        var handler = scope.ServiceProvider.GetRequiredService<RebuildNoteProjectionCommandHandler>();
        try
        {
            var result = await handler.HandleAsync(vaultId, cancellationToken);
            await output.WriteLineAsync(
                $"Projeção reconstruída: vault={vaultId} notas={result.Projected} removidas={result.Removed}");
            return 0;
        }
        catch (VaultDirectoryNotFoundException exception)
        {
            await error.WriteLineAsync($"{exception.Message} Nenhuma projeção foi alterada.");
            return VaultUnavailableExitCode;
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            // Apenas o tipo é exibido: mensagens de IO ou banco podem conter caminhos e trechos de notas.
            await error.WriteLineAsync(
                $"Falha inesperada ao reconstruir a projeção do vault '{vaultId}': {exception.GetType().Name}.");
            return UnexpectedFailureExitCode;
        }
    }

    private static bool IsValidVaultId(string value) =>
        value.Length is > 0 and <= 64 &&
        value.All(character => character is (>= 'a' and <= 'z') or (>= '0' and <= '9') or '-');
}

/// <summary>
/// Resultado da interpretação dos argumentos do comando de reconstrução.
/// </summary>
/// <param name="IsRequested">Indica se o comando foi solicitado.</param>
/// <param name="VaultId">Vault válido, quando a invocação é válida.</param>
public sealed record RebuildProjectionInvocation(bool IsRequested, string? VaultId)
{
    /// <summary>Execução normal do worker, sem comando.</summary>
    public static RebuildProjectionInvocation NotRequested { get; } = new(false, null);

    /// <summary>Comando solicitado com argumentos inválidos.</summary>
    public static RebuildProjectionInvocation Invalid { get; } = new(true, null);

    /// <summary>Indica se o comando foi solicitado com argumentos inválidos.</summary>
    public bool IsInvalid => IsRequested && VaultId is null;

    /// <summary>Cria uma invocação válida.</summary>
    /// <param name="vaultId">Vault a reconstruir.</param>
    /// <returns>A invocação.</returns>
    public static RebuildProjectionInvocation For(string vaultId) => new(true, vaultId);
}
