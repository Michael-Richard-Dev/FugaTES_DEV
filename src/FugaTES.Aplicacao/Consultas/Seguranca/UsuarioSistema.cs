namespace FugaTES.Aplicacao.Consultas.Seguranca;

/// <summary>
/// Um usuario do FugaTES, como a tela de cadastro o ve.
/// </summary>
/// <remarks>
/// E O USUARIO DO NOSSO BANCO, e nao do SAP. A tabela <c>fugates.usuario</c> existe so para
/// entrar no sistema; o SAP tem credencial propria, por outro caminho, e nada aqui a toca.
///
/// NAO HA SENHA NESTE REGISTRO, e a ausencia e o ponto. A coluna <c>senha_texto</c> existe no
/// banco e o select que alimenta este registro NAO a nomeia. Uma tela que listasse senhas as
/// poria na memoria de toda estacao que abrisse a lista, e bastaria uma captura de tela para
/// vazar todas. O campo Senha da tela serve para DEFINIR uma nova, nunca para mostrar a atual.
/// </remarks>
/// <param name="Login">O que se digita na tela de acesso.</param>
/// <param name="Nome">Nome de exibicao.</param>
/// <param name="Ativo">Falso impede a entrada mesmo com a senha certa.</param>
/// <param name="Perfil">Um dos quatro de <see cref="PerfisAcesso"/>. Decide o que ele ve no menu.</param>
public sealed record UsuarioSistema(string Login, string Nome, bool Ativo, string Perfil);

/// <summary>A lista de usuarios de um ambiente, com a contagem que o servidor viu.</summary>
/// <param name="Total">Quantos existem na tabela. Igual a <c>Usuarios.Count</c> hoje; fica
/// separado para o dia em que a lista for paginada e os dois deixarem de coincidir.</param>
public sealed record UsuariosSnapshot(int Total, IReadOnlyList<UsuarioSistema> Usuarios);
