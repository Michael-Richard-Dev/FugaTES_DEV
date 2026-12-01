using FugaTES.Persistencia.Consultas.UnifiedDev;
using FugaTES.WinForms.Monitor;

namespace FugaTES.WinForms.Autenticacao;

/// <summary>Resultado de uma tentativa de login.</summary>
/// <param name="Sucesso">Verdadeiro so quando usuario e senha conferem e o usuario esta ativo.</param>
/// <param name="Mensagem">Texto para o operador. Nunca distingue "usuario inexistente" de "senha errada".</param>
/// <param name="NomeUsuario">Nome de exibicao, quando houve sucesso.</param>
/// <param name="Perfil">Qual dos quatro perfis ele tem. E o que o painel usa para montar o menu.</param>
public sealed record ResultadoLogin(bool Sucesso, string Mensagem, string? NomeUsuario = null, string? Perfil = null);

/// <summary>Quem sabe conferir usuario e senha.</summary>
public interface IAutenticadorUsuario
{
    Task<ResultadoLogin> AutenticarAsync(string login, string senha, CancellationToken ct = default);
}

/// <summary>
/// Confere o login pela API privada de leitura - o MESMO caminho por onde o desktop le contratos,
/// monitor e MasterData, com o mesmo tunel, a mesma chave e a porta remota do ambiente desta
/// instalacao.
/// <para>
/// O DESKTOP CONTINUA SEM CREDENCIAL DE BANCO. Esta estacao nao abre conexao com o PostgreSQL para
/// autenticar ninguem: ela pergunta, e quem consulta a tabela <c>fugates.usuario</c> e o servidor,
/// com a identidade de leitura do ambiente dele. A senha gravada nunca chega aqui.
/// </para>
/// <para>
/// E FECHADO POR FALTA: sem o caminho de leitura, ninguem entra. O desktop e um monitor somente
/// leitura, e sem esse caminho ele nao teria nada para mostrar depois do login - deixar entrar
/// seria abrir uma janela vazia e, pior, dizer que a senha foi conferida quando nao foi.
/// </para>
/// </summary>
public sealed class AutenticadorUsuarioApiPrivada(Func<string, string, CancellationToken, Task<VerificacaoLogin>> verificar) : IAutenticadorUsuario
{
    public async Task<ResultadoLogin> AutenticarAsync(string login, string senha, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(login) || string.IsNullOrEmpty(senha))
            return new(false, "Informe usuário e senha.");

        try
        {
            var veredito = await verificar(login.Trim(), senha, ct);

            // Usuario inexistente e senha errada chegam com o MESMO codigo, de proposito: ver
            // DevUnifiedLoginStore. A tela so repete o que o servidor decidiu.
            return veredito switch
            {
                { Sucesso: true, Codigo: DevUnifiedLoginStore.CodigoOk } => new(true, string.Empty, veredito.NomeUsuario),
                { Codigo: DevUnifiedLoginStore.CodigoUsuarioInativo } => new(false, "Usuário inativo. Procure o administrador."),
                _ => new(false, "Usuário ou senha inválidos."),
            };
        }
        catch (Exception erro)
        {
            // Falha de infraestrutura NAO pode parecer senha errada: quem opera ficaria tentando de
            // novo sem chance de acertar. O codigo vai junto porque e ele que diz o que fazer -
            // READ_PROFILE_REQUIRED e perfil da instalacao, SSH_BINDING_REQUIRED e tunel.
            return new(false, "Não foi possível consultar os usuários: " + Codigo(erro));
        }
    }

    internal static string Codigo(Exception erro)
        => erro is PhysicalConnectionException falha ? falha.Code : erro.GetType().Name;
}

/// <summary>
/// O autenticador de uma estacao que nao tem caminho de consulta aos usuarios. Recusa toda
/// tentativa dizendo POR QUE - uma tela que repetisse "usuário ou senha inválidos" faria o
/// operador trocar a senha dele para resolver um problema de binding.
/// </summary>
public sealed class AutenticadorIndisponivel(string codigo) : IAutenticadorUsuario
{
    public Task<ResultadoLogin> AutenticarAsync(string login, string senha, CancellationToken ct = default)
        => Task.FromResult(new ResultadoLogin(false, "Consulta de usuários indisponível nesta estação: " + codigo));
}
