using FugaTES.Aplicacao.Configuracao;

namespace FugaTES.Callback.Http;

/// <summary>
/// O ambiente EM CUJO BANCO este receptor de devolutiva SD escreve.
///
/// Existe como tipo proprio, e nao como AmbienteBanco registrado solto, porque o container do
/// receptor hospeda tambem o callback do ACM e a admissao Toledo: um AmbienteBanco anonimo ali
/// seria ambiguo, e a ambiguidade apareceria como o ambiente errado numa conferencia, nao como
/// erro de partida.
///
/// Derivado da CADEIA DE CONEXAO, nao de um rotulo de configuracao: a devolutiva tem de pertencer
/// ao ambiente cujos dados vao ser alterados, e e a cadeia que decide quais sao.
/// </summary>
public sealed record AmbienteDevolutivaSd(AmbienteBanco Valor);
