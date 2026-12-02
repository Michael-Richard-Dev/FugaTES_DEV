using FugaTES.WinForms.Controles;

namespace FugaTES.WinForms.Seguranca;

/// <summary>Os cartoes do menu Seguranca: usuarios, e perfis e permissoes.</summary>
/// <remarks>
/// <para>
/// Mesma tela de cartoes do Modulo e do Cadastro - ver <see cref="TelaDeCartoes{T}"/> -, so que com
/// esta lista. Os nomes vem de <see cref="AreasSeguranca.Nome"/>, que ja era a fonte deles.
/// </para>
/// <para>
/// USUARIOS PODE NASCER INDISPONIVEL, e e a razao de o selo existir nesta tela: a lista de
/// usuarios depende da sessao unificada, que e quem abre a conexao com o banco do ambiente. Sem
/// ela a tela nao faz sentido - mostraria uma lista vazia, que pareceria um ambiente sem usuario
/// nenhum. Antes isso so se descobria clicando, e a janela respondia "destino ainda nao definido";
/// agora o cartao diz antes.
/// </para>
/// <para>
/// OS ICONES SAO DA FONTE DO WINDOWS (Segoe MDL2 Assets), escapados e com nome pelo mesmo motivo
/// de <see cref="Modulos.CartoesDeModulos"/>, e conferidos numa tira renderizada: duas pessoas
/// para usuarios, cracha com escudo para perfis e permissoes. O cadeado da lateral NAO foi
/// reusado - ele e o rotulo do menu inteiro, e repeti-lo num cartao so diria "seguranca" duas
/// vezes sem dizer qual das duas areas.
/// </para>
/// </remarks>
internal static class CartoesDeSeguranca
{
    private const char IconeUsuarios = '\uE716';
    private const char IconePerfis = '\uE7EF';

    /// <param name="disponivel">Se a area abre AGORA; ver a nota sobre Usuarios.</param>
    internal static TelaDeCartoes<AreaSeguranca> Criar(Func<AreaSeguranca, bool> disponivel)
    {
        var cartoes = new List<CartaoDoMenu<AreaSeguranca>>
        {
            new(AreaSeguranca.Usuarios, AreasSeguranca.Nome(AreaSeguranca.Usuarios),
                "Quem entra no FugaTES, e com qual perfil.",
                IconeUsuarios, IdentidadeVisualFugaTes.Verde, Keys.F1, disponivel(AreaSeguranca.Usuarios)),

            new(AreaSeguranca.Perfis, AreasSeguranca.Nome(AreaSeguranca.Perfis),
                "O que cada perfil alcanca no sistema.",
                IconePerfis, IdentidadeVisualFugaTes.Ambar, Keys.F2, disponivel(AreaSeguranca.Perfis)),
        };

        return new TelaDeCartoes<AreaSeguranca>("Segurança do FugaTES", cartoes);
    }
}
