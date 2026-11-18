deviceToFormat   = '';
deviceToUnmount  = '';
deviceToMount    = '';

$(document).ready(function() {

    $(document).on('reveal.facebox', function(el) {

        if(deviceToFormat!='') {
            dev = deviceToFormat;
        }
        if(deviceToUnmount!='') {
            dev = deviceToUnmount;
        }
        if(deviceToMount!='') {
            dev = deviceToMount;
        }

        header = $('#fheader','#facebox').val(); 
        $('.title','#facebox').text(header+' '+dev);
    });

    $(document).on('close.facebox', function(el) {
        deviceToFormat  = '';
        deviceToMount   = '';
        deviceToUnmount = '';
    });

});

function showFormat(dev) {
    deviceToFormat=dev;
    deviceToUnmount='';
    deviceToMount='';
    jQuery.facebox({ div: '#formatdialog' });
}

function showUmount(dev) {
    deviceToFormat='';
    deviceToMount='';
    deviceToUnmount=dev;
    jQuery.facebox({ div: '#umountdialog' });
}

function showMount(dev) {
    deviceToFormat='';
    deviceToUnmount='';
    deviceToMount=dev;
    jQuery.facebox({ div: '#mountdialog' });
}

function formatDevice(ev) {
    if (ev) ev.preventDefault();
    if(deviceToFormat=='') {
        jQuery(document).trigger('close.facebox');
    } else {
        dev = deviceToFormat;
        format = $('#facebox').find('#format').val()
        jQuery(document).trigger('close.facebox');
        $('#targetdevice').val(dev);
        $('#targetaction').val('format');
       
        $('#format').val(format);
        $('#formdevice').trigger('submit');
    }
}

function umountDevice(ev) {
    if (ev) ev.preventDefault();
    if(deviceToUnmount=='') {
        jQuery(document).trigger('close.facebox');
    } else {
        dev = deviceToUnmount;
        jQuery(document).trigger('close.facebox');
        $('#targetdevice').val(dev);
        $('#targetaction').val('unmount');
        $('#formdevice').trigger('submit');
    }
}

function mountDevice(ev) {
    if (ev) ev.preventDefault();
    if(deviceToMount=='') {
        jQuery(document).trigger('close.facebox');
    } else {
        dev = deviceToMount;
        jQuery(document).trigger('close.facebox');
        $('#targetdevice').val(dev);
        $('#targetaction').val('mount');
        $('#formdevice').trigger('submit');
    }
}
