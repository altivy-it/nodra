using Nodra.Notes.Worker.DependencyInjection;
using Nodra.Notes.Worker.Notes;
using Microsoft.Extensions.Hosting;

var invocation = RebuildProjectionCommand.Parse(args);
if (invocation.IsInvalid)
{
    await Console.Error.WriteLineAsync(RebuildProjectionCommand.Usage);
    return RebuildProjectionCommand.InvalidArgumentsExitCode;
}

var builder = Host.CreateApplicationBuilder(invocation.IsRequested ? [] : args);

builder.Services.AddVaultProvisioningWorker(builder.Configuration, builder.Environment);

using var host = builder.Build();

if (invocation.IsRequested)
{
    // O host não é iniciado: nenhum serviço em background roda durante a reconstrução.
    return await RebuildProjectionCommand.RunAsync(
        host.Services,
        invocation.VaultId!,
        Console.Out,
        Console.Error,
        CancellationToken.None);
}

await host.RunAsync();
return 0;
