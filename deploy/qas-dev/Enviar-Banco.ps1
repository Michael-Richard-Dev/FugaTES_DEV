# Envia para a VM os scripts de banco do QAS. So copia: nada e criado daqui.
#
#   inventariar-cluster.sh   - so LE catalogo do PostgreSQL, nunca altera
#   inventariar-servicos.sh  - so LE systemd, nginx e portas, nunca altera
#   criar-banco-qas.sh       - "conferir" e "ensaio" nao alteram nada; "aplicar" cria o QAS120
#   criar-banco-qas130.sh    - idem, para o QAS130; le o fugates_qas e nao altera ele
#   limpar-nginx.sh          - "conferir" nao altera nada; "aplicar" tira as copias .bak
#   conferir-guarda-motor.sh - so LE; diz se a guarda nova aceitaria o motor como esta hoje
#
# Uso:  .\Enviar-Banco.ps1

[CmdletBinding()]
param([string]$Destino = 'michael@192.168.17.40')

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

Write-Host 'enviando os scripts de banco do QAS'
scp inventariar-cluster.sh criar-banco-qas.sh criar-banco-qas130.sh inventariar-servicos.sh limpar-nginx.sh conferir-guarda-motor.sh "${Destino}:~/"
if ($LASTEXITCODE -ne 0) { throw "scp falhou com codigo $LASTEXITCODE." }

Write-Host ''
Write-Host 'Na VM - o QAS120 (ja aplicado em 06/11/2026; aqui so para conferir):'
Write-Host '  chmod +x ~/inventariar-cluster.sh ~/criar-banco-qas.sh'
Write-Host '  sudo ~/criar-banco-qas.sh conferir   # nao altera nada'
Write-Host '  sudo ~/criar-banco-qas.sh validar    # nao altera nada'
Write-Host ''
Write-Host 'Na VM - o QAS130. A origem e o fugates_qas, que e so LIDO:'
Write-Host '  chmod +x ~/criar-banco-qas130.sh'
Write-Host '  sudo ~/criar-banco-qas130.sh conferir   # nao altera nada'
Write-Host '  sudo ~/criar-banco-qas130.sh ensaio     # nao altera nada'
Write-Host '  sudo ~/criar-banco-qas130.sh aplicar'
Write-Host ''
Write-Host '  Depois do aplicar os seis papeis nascem SEM senha e nao autenticam ainda.'
Write-Host '  O proprio aplicar imprime a lista de \password para voce definir uma a uma,'
Write-Host '  e o "validar" so passa quando todas estiverem definidas.'
Write-Host ''
Write-Host '  chmod +x ~/inventariar-servicos.sh ~/limpar-nginx.sh'
Write-Host '  sudo ~/inventariar-servicos.sh      # nao altera nada'
Write-Host '  sudo ~/limpar-nginx.sh conferir     # nao altera nada'
Write-Host '  sudo ~/limpar-nginx.sh aplicar'
