using FugaTES.Aplicacao.Modelos.Guardian;

namespace FugaTES.Aplicacao.Configuracao;

/// <summary>
/// O CAMPO ADICIONAL QUE DIZ DE QUAL AMBIENTE O PROTOCOLO VEIO.
///
/// Decisao do operador em 07/11/2026: o numero e o <b>1006</b>, nos tres fluxos que criam
/// protocolo no Guardian - contrato (ACM), pedido de compra (MM) e ordem de venda (SD). O Guardian
/// devolve o valor na devolutiva, e e por ele que a devolutiva sabe para qual ambiente responder.
///
/// O 1006 NAO ERA UM NUMERO NOVO. Ate 05/11/2026 ele era o lacre no fluxo SD
/// (<c>CamposProtocoloSd</c>), e desde entao vinha sendo enviado como "0" nos dois fluxos - o
/// lacre passou a vir da "Observacao" e a LEITURA por numero saiu, mas o campo continuou indo
/// vazio. Reaproveita-lo nao quebra nada do nosso lado, porque era peso morto; o risco esta do
/// lado de fora, se algo no Guardian ou na Toledo ainda mapear 1006 como lacre. O operador foi
/// avisado e decidiu o 1006.
///
/// O VALOR NAO E TEXTO LIVRE. Ele passa por <see cref="AmbientesBanco.PorNome"/>, entao so os
/// nomes aprovados saem - "DEV110" ou "QAS120". Um "DEV", um "qas" ou um nome inventado nao viram
/// protocolo: a frase e recusada aqui, antes de ir para o Guardian. E a mesma razao do par
/// (origem, sap-client): rotulo de ambiente que ninguem confere nao vale como ambiente.
/// </summary>
public static class CampoAmbienteGuardian
{
    /// <summary>O numero do campo adicional. Ver o historico do 1006 na doc da classe.</summary>
    public const int Numero = 1006;

    /// <summary>
    /// O campo adicional deste ambiente, pronto para entrar em <c>camposAdicionais</c>.
    /// </summary>
    public static CampoAdicionalGuardianSet26 De(AmbienteBanco ambiente)
        => new(Numero, Exigir(ambiente?.Nome));

    /// <inheritdoc cref="De(AmbienteBanco)"/>
    public static CampoAdicionalGuardianSet26 De(AmbienteSap ambiente)
        => new(Numero, Exigir(ambiente?.Nome));

    /// <summary>
    /// O nome, conferido contra a lista de ambientes aprovados.
    ///
    /// Lanca em vez de devolver nulo: quem monta protocolo sem saber o ambiente nao pode seguir
    /// com um rotulo qualquer - seria exatamente o cruzamento que este campo existe para evitar.
    /// </summary>
    public static string Exigir(string? nome)
        => AmbientesBanco.PorNome(nome)?.Nome
           ?? throw new InvalidOperationException("GUARDIAN_CAMPO_AMBIENTE_NAO_APROVADO");

    /// <summary>
    /// Se a lista de campos adicionais traz o 1006 com o nome DESTE ambiente.
    ///
    /// E o que transforma o campo de rotulo em guarda: sem esta conferencia, um payload do QAS120
    /// montado por um processo do DEV110 ficaria apenas mal rotulado em vez de impossivel.
    /// </summary>
    public static bool Confere(IEnumerable<CampoAdicionalGuardianSet26>? campos, string? nomeEsperado)
    {
        if (campos is null || nomeEsperado is null) return false;
        var esperado = AmbientesBanco.PorNome(nomeEsperado)?.Nome;
        if (esperado is null) return false;
        var achados = campos.Where(c => c is not null && c.Numero == Numero).ToArray();
        // Um so: duas linhas com o mesmo numero e ambiguidade, e o Guardian nao promete qual vence.
        return achados.Length == 1 && string.Equals(achados[0].Valor, esperado, StringComparison.Ordinal);
    }
}
