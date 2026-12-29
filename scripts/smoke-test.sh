#!/usr/bin/env bash
# Teste de fumaça: confirma que as funcionalidades principais respondem.
# CRIA dados de teste no banco; use só no ambiente local e no CI.
# Uso: scripts/smoke-test.sh [URL]   (padrão: http://localhost:8000)
set -euo pipefail
URL="${1:-http://localhost:8000}"

echo "Esperando a aplicação responder em $URL ..."
for i in $(seq 1 30); do
  curl -fsS -o /dev/null "$URL/" 2>/dev/null && break
  if [ "$i" = 30 ]; then echo "ERRO: a aplicação não respondeu"; exit 1; fi
  sleep 2
done
echo "ok  página inicial"

curl -fsS "$URL/create" | grep -q "<form"
echo "ok  formulário de novo restaurante"

NOME="Restaurante Teste $$"
DETALHES=$(curl -fsS -o /dev/null -w '%{redirect_url}' \
  --data-urlencode "restaurant_name=$NOME" \
  --data-urlencode "street_address=Rua A, 1" \
  --data-urlencode "description=Criado pelo teste" "$URL/add")
[ -n "$DETALHES" ]
PAGINA=$(curl -fsS "$DETALHES")
grep -q "$NOME" <<<"$PAGINA"
echo "ok  criar restaurante e ver detalhes"

curl -fsS -o /dev/null \
  --data-urlencode "user_name=Teste" --data-urlencode "rating=5" \
  --data-urlencode "review_text=Avaliacao $$" "$URL/review/${DETALHES##*/}"
PAGINA=$(curl -fsS "$DETALHES")
grep -q "Avaliacao $$" <<<"$PAGINA"
echo "ok  adicionar avaliação"
echo "Tudo certo."
