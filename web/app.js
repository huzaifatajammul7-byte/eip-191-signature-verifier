/* MyNFT Console — UI wiring. Plain DOM, no framework, no dependencies. */
(function () {
  'use strict';

  var abi = window.MyNFTAbi;
  var $ = function (id) { return document.getElementById(id); };
  var STORAGE_KEY = 'mynft-console';
  var state = { rpcUrl: '', address: '', loaded: null };

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined && text !== null) node.textContent = text;
    return node;
  }

  function weiToEth(wei) {
    var value = BigInt(wei);
    var whole = value / 1000000000000000000n;
    var frac = (value % 1000000000000000000n).toString().padStart(18, '0').replace(/0+$/, '');
    return frac ? whole.toString() + '.' + frac.slice(0, 6) : whole.toString();
  }

  function shortAddress(address) {
    return address ? address.slice(0, 6) + '…' + address.slice(-4) : '';
  }

  function setStatus(message, kind) {
    var status = $('status');
    status.className = 'status' + (kind ? ' ' + kind : '');
    status.textContent = message;
  }

  function statCard(label, value, options) {
    var opts = options || {};
    var card = el('div', 'stat' + (opts.good ? ' good' : ''));
    card.appendChild(el('div', 'k', label));
    var valueNode = el('div', 'v' + (opts.small ? ' mono-sm' : '') + (opts.bad ? ' bad' : ''), value);
    if (opts.title) valueNode.title = opts.title;
    card.appendChild(valueNode);
    if (opts.sub) card.appendChild(el('div', 'sub', opts.sub));
    return card;
  }

  function renderState(data) {
    var f = data.fields;
    var grid = $('state-grid');
    grid.textContent = '';

    var name = f.name.ok ? f.name.value : '—';
    var symbol = f.symbol.ok ? f.symbol.value : '—';
    grid.appendChild(statCard('Collection', name, {
      sub: symbol,
      bad: !f.name.ok,
      title: f.name.ok ? '' : f.name.error
    }));

    grid.appendChild(statCard('Owner', f.owner.ok ? shortAddress(f.owner.value) : '—', {
      small: true,
      bad: !f.owner.ok,
      sub: f.owner.ok ? f.owner.value : f.owner.error
    }));

    grid.appendChild(statCard('Minted / max supply',
      (f.totalMinted.ok ? f.totalMinted.value.toString() : '—') + ' / ' +
      (f.maxSupply.ok ? f.maxSupply.value.toString() : '—'), {
        sub: f.remainingSupply.ok ? f.remainingSupply.value.toString() + ' remaining' : '',
        bad: !f.totalMinted.ok
      }));

    grid.appendChild(statCard('Mint price', f.mintPrice.ok ? weiToEth(f.mintPrice.value) + ' ETH' : '—', {
      good: true,
      sub: f.mintPrice.ok ? f.mintPrice.value.toString() + ' wei' : f.mintPrice.error
    }));

    grid.appendChild(statCard('Sale', f.saleActive.ok ? (f.saleActive.value ? 'Open' : 'Closed') : '—', {
      good: f.saleActive.ok && f.saleActive.value,
      bad: !f.saleActive.ok,
      sub: f.saleActive.ok ? 'public mint ' + (f.saleActive.value ? 'enabled' : 'paused') : f.saleActive.error
    }));

    grid.appendChild(statCard('Next token id', f.nextTokenId.ok ? '#' + f.nextTokenId.value.toString() : '—', {
      sub: 'starts at 1'
    }));

    grid.appendChild(statCard('Cost of 3', f.totalCost3.ok ? weiToEth(f.totalCost3.value) + ' ETH' : '—', {
      sub: f.totalCost3.ok ? 'totalCost(3)' : f.totalCost3.error
    }));

    grid.appendChild(statCard('Contract balance', weiToEth(data.balanceWei) + ' ETH', {
      sub: 'withdrawable by owner'
    }));

    grid.appendChild(statCard('Base URI', f.baseURI.ok && f.baseURI.value ? f.baseURI.value : (f.baseURI.ok ? '(empty)' : '—'), {
      small: true,
      bad: !f.baseURI.ok,
      sub: f.hardCap.ok ? 'HARD_CAP ' + f.hardCap.value.toString() : ''
    }));

    $('state-meta').textContent =
      data.chainName + ' (chain ' + BigInt(data.chainId).toString() + ') · block ' + data.blockNumber +
      ' · ' + data.address;

    $('state-section').classList.remove('hidden');
    $('inspect-section').classList.remove('hidden');
  }

  function persist() {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify({ rpcUrl: state.rpcUrl, address: state.address }));
    } catch (error) { /* storage can be blocked; not important */ }
  }

  function restore() {
    var params = new URLSearchParams(window.location.search);
    var rpc = params.get('rpc');
    var address = params.get('address');
    if (!rpc || !address) {
      try {
        var saved = JSON.parse(localStorage.getItem(STORAGE_KEY) || 'null');
        if (saved) {
          rpc = rpc || saved.rpcUrl;
          address = address || saved.address;
        }
      } catch (error) { /* ignore */ }
    }
    if (rpc) $('rpc').value = rpc;
    if (address) $('address').value = address;
    return { rpc: rpc, address: address };
  }

  function load() {
    var rpcUrl = $('rpc').value.trim();
    var address = $('address').value.trim();

    if (!rpcUrl) {
      setStatus('Enter an RPC URL — for a local chain that is http://127.0.0.1:8545.', 'bad');
      return;
    }
    if (!abi.isAddress(address)) {
      setStatus('That contract address is not a valid 20-byte hex address.', 'bad');
      return;
    }

    state.rpcUrl = rpcUrl;
    state.address = address;
    persist();

    var button = $('load-btn');
    button.disabled = true;
    setStatus('Reading ' + address + ' …');

    abi.load(rpcUrl, address).then(function (data) {
      state.loaded = data;
      renderState(data);
      if (data.fields.name.ok) {
        setStatus('Connected to ' + data.chainName + ' · ' + data.fields.name.value + ' (' + data.fields.symbol.value + ')', 'ok');
      } else {
        setStatus('Chain responded, but the contract reads failed: ' + data.fields.name.error, 'bad');
      }
    }).catch(function (error) {
      $('state-section').classList.add('hidden');
      $('inspect-section').classList.add('hidden');
      setStatus('Could not reach that RPC: ' + (error && error.message ? error.message : error) +
        ' — check the URL, and that the node allows browser (CORS) requests.', 'bad');
    }).then(function () {
      button.disabled = false;
    });
  }

  function readToken() {
    if (!state.loaded) return;
    var tokenId = $('token-id').value.trim() || '0';
    var out = $('token-out');
    out.textContent = 'Reading token #' + tokenId + ' …';
    abi.readToken(state.rpcUrl, state.address, tokenId).then(function (result) {
      out.textContent = '';
      var ownerLine = el('div');
      ownerLine.appendChild(el('span', 'lbl', 'ownerOf → '));
      ownerLine.appendChild(el('span', result.owner.ok ? '' : '', result.owner.ok ? result.owner.value : 'revert: ' + result.owner.error));
      out.appendChild(ownerLine);

      var uriLine = el('div');
      uriLine.appendChild(el('span', 'lbl', 'tokenURI → '));
      uriLine.appendChild(el('span', '', result.tokenURI.ok ? (result.tokenURI.value || '(empty)') : 'revert: ' + result.tokenURI.error));
      out.appendChild(uriLine);
    });
  }

  function priceMint() {
    if (!state.loaded) return;
    var quantity = $('qty').value.trim() || '1';
    var out = $('cost-out');
    out.textContent = 'Pricing ' + quantity + ' token(s) …';
    abi.readCost(state.rpcUrl, state.address, quantity).then(function (result) {
      out.textContent = '';
      var line = el('div');
      line.appendChild(el('span', 'lbl', 'totalCost(' + quantity + ') → '));
      line.appendChild(el('span', '', result.ok ? weiToEth(result.value) + ' ETH (' + result.value.toString() + ' wei)' : 'revert: ' + result.error));
      out.appendChild(line);
    });
  }

  $('connect-form').addEventListener('submit', function (event) {
    event.preventDefault();
    load();
  });
  $('token-btn').addEventListener('click', readToken);
  $('cost-btn').addEventListener('click', priceMint);

  var initial = restore();
  if (initial.rpc && initial.address && abi.isAddress(initial.address)) load();
})();
