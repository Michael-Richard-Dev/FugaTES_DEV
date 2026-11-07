using FugaTES.Aplicacao.Configuracao;
using FugaTES.Aplicacao.Contratos.Sd;
using FugaTES.Persistencia.MotorIntegracao;
using FugaTES.Persistencia.Sd;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Npgsql;

namespace FugaTES.Callback.Http;

/// <summary>
/// Liga o receptor da devolutiva SD ao PostgreSQL 5433, com a mesma exigencia de vinculo
/// dedicado do receptor Toledo: host, porta, banco, schema e PAPEL conferidos, senha por
/// passfile. Um vinculo trocado nao vira gravacao no banco errado.
///
/// Desligado por padrao: sem ToledoInbound:SdVendaEnabled=true nada e registrado, e o endpoint
/// responde 503 em vez de gravar.
/// </summary>
public static class DevolutivaSdComposition
{
    public const string DataSourceKey = "SD_DEVOLUTIVA_DEV_5433";
    public const string Flag = "SdInbound:DevolutivaEnabled";

    public static bool Configure(IServiceCollection services, IConfiguration configuration)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(configuration);

        var flag = configuration[Flag];
        // Valor ambiguo e erro, nao "desligado por via das duvidas": um "sim" ou "1" no arquivo
        // passaria despercebido como desligado.
        if (flag is not null && !bool.TryParse(flag, out _))
            throw new InvalidOperationException($"{Flag} must be explicit true/false.");
        if (!bool.TryParse(flag, out var habilitado) || !habilitado) return false;

        // OS DOIS AMBIENTES, e este e o unico lugar do receptor onde isso vale hoje.
        //
        // O receptor Toledo e o ACM continuam no DEV110: ampliar e acrescentar um ambiente AQUI,
        // deliberadamente, e nao afrouxar a guarda la dentro. O par banco+papel continua sendo
        // conferido junto, entao o fugates_qas so e aceito com o papel do QAS.
        var ambientes = new[] { AmbientesBanco.Dev110, AmbientesBanco.Qas120 };
        var cs = ToledoCallbackComposition.ValidateDedicatedBinding(
            configuration.GetConnectionString("SdDevolutiva") ?? configuration.GetConnectionString("Toledo"),
            ambientes);
        services.AddKeyedSingleton<NpgsqlDataSource>(DataSourceKey, (_, _) => NpgsqlDataSourceFactory.CriarAcm(cs, ambientes));

        // O AMBIENTE DESTE RECEPTOR, tirado da cadeia que acabou de ser validada. O par banco+papel
        // ja foi conferido junto por ValidateDedicatedBinding; aqui so se le qual dos dois ficou.
        var cadeia = new Npgsql.NpgsqlConnectionStringBuilder(cs);
        services.TryAddSingleton(new AmbienteDevolutivaSd(
            AmbientesBanco.Por(cadeia.Database, cadeia.Username, ambientes)
            ?? throw new InvalidOperationException("SD_DEVOLUTIVA_AMBIENTE_NAO_DERIVADO")));
        services.TryAddScoped<IDevolutivasSdRepositorio>(sp =>
            new DevolutivasSdPostgreSql(sp.GetRequiredKeyedService<NpgsqlDataSource>(DataSourceKey)));
        return true;
    }
}
